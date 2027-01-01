-- Server exports are for trusted resources. Branch requests always scope the
-- borrower to the current character or an authorised job in B.loanRequest.
local B,J=EWE.Bank,EWE.Jobs
local day,size=86400,12
local function jobType(j)
    return j.BankOwnerType or (j.Type=='government' and 'government' or 'business')
end
exports('BankFinanceProfiles',function(char)
    local profiles={}
    for name,j in pairs(J.jobs) do
        if not j.Archived and B.jobLoanRights(char,name).ViewLoans then
            profiles[#profiles+1]={job=name,ownerType=jobType(j),title=j.Title}
        end
    end
    table.sort(profiles,function(a,b) return a.title<b.title end)
    return profiles
end)
function B.merchantName(key)
    local name=key and key:match('^business:(.+)')
    return name and (J.jobs[name] or {}).Title or name
end
local function agreement(a)
    local t=a.terms
    return {Start=t.Start,TermDays=t.TermDays,AnnualInterestRate=t.AnnualInterestRate,
        Interval=t.Interval,Deposit=t.Deposit,Schedule=t.Schedule,TotalInterest=t.TotalInterest,
        TotalRepayable=t.TotalRepayable,Principal=a.principal,Currency=a.currency,Product=a.product,
        Lender=t.LenderName,Merchant=t.MerchantName,
        RepaymentNumber=t.OriginalRepaymentNumber,GraceDays=t.GraceDays,DefaultDays=t.DefaultDays}
end
function B.loanStatement(a)
    local now=os.time()
    local payments=B.loanPayments(a.id)
    local paid,interest=0,0
    for _,p in ipairs(payments) do
        paid,interest=paid+p.principal+p.interest,interest+p.interest
        p.reference_key=nil
    end
    local settled=a.terms.SettledAt
    local elapsed=settled and math.max(0,settled-a.terms.Start)
    local settlement=a.outstanding+a.accrued+B.accrual(a,now)
    return {settlement=settlement,outstanding=a.outstanding,accrued=settlement-a.outstanding,status=a.status,repayment=a.repayment,
        next_due=a.next_due,interest=B.interestHistory(a,now),terms=agreement(a),
        projected=B.projectedSchedule(a),payments=payments,account=B.loanAccount(a.id),
        settled=settled,days=elapsed and (elapsed+day-1)//day,totalPaid=paid,interestPaid=interest}
end
local function pageIndex(d)
    return B.int(d.Page or 0,0,1000000)
end
local function timeline(subject,d)
    local days=d.Days or 0
    B.check(days==0 or days==7 or days==30 or days==90)
    local now=os.time()
    local start=days==0 and 0 or now-days*day
    local page=pageIndex(d)
    local rows=MySQL.query.await([[SELECT reason,points,score,issued,event_name FROM ewe_bank_credit_history
        WHERE subject=? AND issued>=? ORDER BY id DESC LIMIT ? OFFSET ?]],{subject,start,size+1,page*size})
    local more=#rows>size
    if more then table.remove(rows) end
    -- End-of-day score plus the opening value before the selected window.
    local points=MySQL.query.await([[SELECT issued,score FROM ewe_bank_credit_history
        WHERE id IN (SELECT MAX(id) FROM ewe_bank_credit_history WHERE subject=? AND issued>=?
        GROUP BY issued DIV 86400) ORDER BY id]],{subject,start})
    local first=MySQL.single.await([[SELECT issued,score-points AS initial FROM ewe_bank_credit_history
        WHERE subject=? AND issued>=? ORDER BY id LIMIT 1]],{subject,start})
    if first then table.insert(points,1,{issued=days==0 and first.issued or start,score=first.initial}) end
    if not first and start>0 then
        local score=B.score(subject)
        points={{issued=start,score=score},{issued=now,score=score}}
    end
    return {events=rows,points=points,more=more,page=page,now=now,start=start}
end
-- Apply the same visibility predicate to totals and every page. Organisation
-- permissions are evaluated once per distinct linked account, including closed ones.
local function visibleLoans(subject,char)
    local where,args='l.borrower=?',{subject}
    if char and subject~='character:'..char then
        local ids={}
        for _,a in ipairs(MySQL.query.await([[SELECT repayment,MIN(status) AS status
            FROM ewe_bank_loans WHERE borrower=? GROUP BY repayment]],{subject})) do
            a.borrower=subject
            if B.canAccessLoan(a,char,'ViewLoans') then
                ids[#ids+1]='?'
                args[#args+1]=a.repayment
            end
        end
        if #ids==0 then return '0=1',{} end
        where=where..' AND l.repayment IN ('..table.concat(ids,',')..')'
    end
    return where,args
end
local function portfolio(subject,char,d)
    local page=pageIndex(d)
    local search=d.Search or ''
    B.check(type(search)=='string' and #search<=160)
    if d.From then B.int(d.From,0) end
    if d.To then B.int(d.To,0) end
    local result={loans={},summary={},page=page,count=0,active=0,paid=0,lenders={},products={},alerts={}}
    local where,args=visibleLoans(subject,char)
    local owing={}
    local function totals(code,principal,interest)
        local t=result.summary[code] or {borrowed=0,owing=0,interest=0}
        result.summary[code]=t
        t.borrowed=t.borrowed+tonumber(principal)
        t.interest=t.interest+tonumber(interest or 0)
        return t
    end
    local function accumulate(a)
        local t=totals(a.currency,a.principal,a.interestPaid)
        local terms=json.decode(a.terms)
        a.opened,a.lender=terms.Start,terms.LenderName
        result.lenders[a.lender],result.products[a.product]=true,true
        a.owing=0
        if a.status=='paid' then result.paid=result.paid+1
        else
            a.terms=terms
            a.owing=B.settlement(a)
            owing[a.id]=a.owing
            t.owing=t.owing+a.owing
            result.active=result.active+1
            if a.status~='active' or a.next_due<=os.time() then
                result.alerts[#result.alerts+1]={id=a.id,label=a.label,product=a.product,status=a.status,due=a.next_due}
            end
        end
        a.terms,a.interestPaid=nil,nil
    end
    local base=[[SELECT l.id,l.product,l.currency,l.lender,l.status,l.principal,
        l.outstanding,l.accrued,l.next_due,l.repayment,l.terms,f.label AS label,
        n.public_number AS number,
        (SELECT SUM(p.interest) FROM ewe_bank_loan_payments p WHERE p.loan_id=l.id) AS interestPaid
        FROM ewe_bank_loans l JOIN ewe_financial_accounts f ON f.account_number=l.id
        JOIN ewe_bank_numbers n ON n.token=l.id WHERE ]]..where
    -- Most borrowers fit on one page. Avoid sorting or aggregating the full
    -- archive to find that out. The extra row is only a continuation marker.
    if page==0 and search=='' and not (d.Status or d.Currency or d.Product or d.Lender or d.From or d.To) then
        local first=MySQL.query.await(base..' LIMIT '..(size+1),args)
        if #first<=size then
            for _,a in ipairs(first) do accumulate(a) end
            table.sort(first,function(a,b)
                if a.opened==b.opened then return a.id<b.id end
                return a.opened>b.opened
            end)
            result.loans,result.count,result.more=first,#first,false
            return result
        end
    end
    -- Active agreements need exact live accrual. Only aggregate values and
    -- lender labels cross the database boundary for off-page settled loans.
    for _,a in ipairs(MySQL.query.await(base.." AND l.status<>'paid'",args)) do accumulate(a) end
    for _,a in ipairs(MySQL.query.await([[SELECT l.currency,l.product,l.lender,
        JSON_UNQUOTE(JSON_EXTRACT(l.terms,'$.LenderName')) AS lender_name,
        COUNT(*) AS qty,SUM(l.principal) AS borrowed,
        SUM((SELECT SUM(p.interest) FROM ewe_bank_loan_payments p WHERE p.loan_id=l.id)) AS interest
        FROM ewe_bank_loans l WHERE ]]..where..[[ AND l.status='paid'
        GROUP BY l.currency,l.product,l.lender,lender_name]],args)) do
        totals(a.currency,a.borrowed,a.interest)
        result.lenders[a.lender_name]=true
        result.products[a.product]=true
        result.paid=result.paid+tonumber(a.qty)
    end
    result.count=result.active+result.paid
    result.more=false
    if result.count==0 then return result end
    local sql=[[ FROM (SELECT l.id,l.product,l.currency,l.status,l.principal,l.outstanding,l.accrued,
        l.next_due,l.repayment,f.label AS label,n.public_number AS number,
        CAST(JSON_EXTRACT(l.terms,'$.Start') AS SIGNED) AS opened,
        JSON_UNQUOTE(JSON_EXTRACT(l.terms,'$.LenderName')) AS lender FROM ewe_bank_loans l
        JOIN ewe_financial_accounts f ON f.account_number=l.id
        JOIN ewe_bank_numbers n ON n.token=l.id WHERE ]]..where..') portfolio WHERE 1=1'
    local filtered=false
    for key,expr in pairs({Status='status=',Currency='currency=',Product='product=',Lender='lender=',From='opened>=',To='opened<'}) do
        if d[key] then
            B.check(key=='From' or key=='To' or type(d[key])=='string' and #d[key]<=160)
            sql=sql..' AND '..expr..'?'
            args[#args+1]=d[key]
            filtered=true
        end
    end
    if search~='' then
        sql=sql..[[ AND INSTR(LOWER(CONCAT_WS(' ',label,number,REPLACE(number,'-',''),lender,product,currency,status)),LOWER(?))>0]]
        args[#args+1]=search
        filtered=true
    end
    if filtered then result.count=tonumber(MySQL.scalar.await('SELECT COUNT(*)'..sql,args)) end
    args[#args+1]=size
    args[#args+1]=page*size
    result.loans=MySQL.query.await('SELECT *'..sql..' ORDER BY opened DESC,id LIMIT ? OFFSET ?',args)
    for _,a in ipairs(result.loans) do a.owing=owing[a.id] or 0 end
    result.more=result.count>(page+1)*size
    return result
end
local function creditReport(subject,char,bank)
    local report=portfolio(subject,char,{})
    local policy=B.policy
    local credit=MySQL.single.await([[SELECT COALESCE(SUM(points),0) AS delta,
        (SELECT score FROM ewe_bank_credit_history WHERE subject=? ORDER BY id DESC LIMIT 1) AS score
        FROM ewe_bank_credit_history WHERE subject=? AND issued>=?]],{subject,subject,os.time()-30*day})
    local score=credit.score or policy.Credit.Start
    report.score,report.rating=score,B.tier(score).Rating
    report.min,report.max=policy.Credit.Min,policy.Credit.Max
    report.change=tonumber(credit.delta)
    report.tiers,report.guidance,report.offers={},{},{}
    for _,t in ipairs(policy.Lending.Tiers) do
        table.insert(report.tiers,1,{label=t.Rating,score=t.Score})
        if t.Score>score then report.nextRating,report.required=t.Rating,t.Score-score end
    end
    for key,event in pairs(policy.Credit.Events) do
        if event.Points>0 then table.insert(report.guidance,key) end
    end
    table.sort(report.guidance)
    local kind=subject:match('^([^:]+):')
    local snapshot=B.borrowerSnapshot(subject,score)
    for name,product in pairs(policy.Lending.Products) do
        if (kind=='character')==(not product.Organisation) then
            for code in pairs(policy.Lending.ExposurePercent) do
                if policy.Currencies[code] and policy.Currencies[code].Loans then
                    local ok,v=pcall(B.eligibility,{Lender=bank,Product=name,Currency=code},snapshot)
                    local offer={product=name,currency=code,eligible=ok,minimum=product.Minimum,terms=product.Terms,
                        merchant=product.Merchant,deposit=product.Deposit,score=product.Score}
                    if ok then offer.maximum,offer.rate=v.AvailableCredit,v.AnnualInterestRate
                    else offer.reason=type(v)=='string' and v:match('^[A-Z_]+$') and v or 'UNAVAILABLE' end
                    table.insert(report.offers,offer)
                end
            end
        end
    end
    return report
end
function B.reportRequest(subject,char,d,place)
    if d.action=='timeline' then return timeline(subject,d) end
    if d.action=='loans' then return portfolio(subject,char,d) end
    return creditReport(subject,char,place.Bank)
end
B.export('GetCreditReport',function(d) return creditReport(B.subject(d),nil,d.Lender) end,true)
B.export('GetCreditTimeline',function(d) return timeline(B.subject(d),d) end,true)
B.export('GetLoanHistory',function(d) return portfolio(B.subject(d),nil,d) end,true)
B.export('GetLoanSummary',function(d) return portfolio(B.subject(d),nil,{}).summary end,true)
B.export('GetLoanStatement',function(d) return B.loanStatement(B.readLoan(d.Id)) end)
B.export('GetLoanAgreement',function(d) return agreement(B.readLoan(d.Id)) end,true)
