local B=EWE.Bank
local check,q=B.check,B.query
local quotes={}
local day=86400
local function loanDescription(product,action)
    return product:gsub('_',' '):gsub('^%l',string.upper)..' '..action
end
-- Compare multiple products against one borrower snapshot. Quotes and
-- issuance always load a fresh snapshot inside the writer lock.
function B.borrowerSnapshot(subject,score)
    return {subject=subject,score=score or B.score(subject),loans=MySQL.query.await([[
        SELECT product,status,next_due,currency,outstanding,accrued
        FROM ewe_bank_loans WHERE borrower=? AND status<>'paid']],{subject})}
end
function B.eligibility(d,snapshot)
    check(B.policy.Lending.Enabled,'LENDING_DISABLED')
    local subject=snapshot.subject
    local p=check(B.policy.Lending.Products[d.Product],'UNKNOWN_PRODUCT')
    check((subject:match('^character:')~=nil)==(not p.Organisation),'INVALID_BORROWER')
    local bank=check(B.policy.Banks[d.Lender or B.policy.DefaultBank],'UNKNOWN_BANK')
    local code=d.Currency or B.policy.DefaultCurrency
    local currency=B.policy.Currencies[code]
    local weight=check(currency and currency.Loans and B.policy.Lending.ExposurePercent[code],'UNSUPPORTED_CURRENCY')
    local score=snapshot.score
    local tier=B.tier(score)
    local debt,count=0,0
    for _,row in ipairs(snapshot.loans) do
        check(row.status~='defaulted','LOAN_DEFAULTED')
        check(row.status=='active' and row.next_due>os.time(),'OUTSTANDING_ARREARS')
        local risk=check(B.policy.Lending.ExposurePercent[row.currency],'UNSUPPORTED_CURRENCY')
        debt=debt+((row.outstanding+row.accrued)*risk+99)//100
        if row.product==d.Product then count=count+1 end
    end
    check(score>=p.Score,'CREDIT_SCORE_TOO_LOW')
    check(count<p.MaxActive,'MAX_ACTIVE_LOANS')
    local limit=math.min(p.Maximum,(tier.Limit-debt)*100//weight)
    check(limit>=p.Minimum,'CREDIT_LIMIT_EXCEEDED')
    local reserve
    if bank.Reserves then
        reserve=check(bank.Reserves[code],'UNSUPPORTED_CURRENCY')
        limit=math.min(limit,tonumber(B.account(reserve,code).balance))
        check(limit>=p.Minimum,'INSUFFICIENT_BANK_FUNDS')
    end
    local rate=tier.Rate+(bank.RateAdjustment or 0)
    B.int(rate,0,10000)
    return {Eligible=true,CreditScore=score,CreditRating=tier.Rating,MaximumPrincipal=p.Maximum,
        OutstandingDebt=debt,AvailableCredit=limit,AnnualInterestRate=rate/100,Rate=rate,
        MinimumDepositPercent=p.Deposit,AvailableTerms=p.Terms,Currency=code,Reserve=reserve,
        Lender=d.Lender or B.policy.DefaultBank,Product=d.Product,Subject=subject}
end
local function eligibility(d)
    return B.eligibility(d,B.borrowerSnapshot(B.subject(d)))
end
-- Equal principal instalments. Simple interest on the declining balance, actual/365.
local function schedule(t,principal,start)
    local rows,total={},0
    local left,carry=principal,0
    local count=(t.TermDays+t.Interval-1)//t.Interval
    for i=1,count do
        local days=math.min(t.Interval,t.TermDays-(i-1)*t.Interval)
        local capital=(left+count-i)//(count-i+1)
        local numerator=left*t.Rate*days+carry
        local interest=numerator//3650000
        carry=numerator%3650000
        left=left-capital
        total=total+interest
        rows[i]={Due=start+math.min(i*t.Interval,t.TermDays)*day,Principal=capital,Interest=interest,Days=days}
    end
    return rows,total
end
local function quote(d,r,preview)
    local t=eligibility(d)
    local p=B.policy.Lending.Products[t.Product]
    d.TermDays=d.TermDays or p.Terms[1]
    local valid=false
    for _,days in ipairs(p.Terms) do if d.TermDays==days then valid=true end end
    check(valid,'INVALID_TERM')
    t.TermDays,t.Interval,t.Branch=d.TermDays,p.Interval,d.Branch
    t.Deposit=B.int(d.Deposit or 0,0)
    if p.Merchant then
        t.Merchant=B.subject({Subject=check(d.Merchant,'INVALID_BUSINESS')})
        check(t.Merchant:match('^business:') and t.Merchant~=t.Subject,'INVALID_BUSINESS')
        local price=B.int(d.PurchasePrice)
        check(t.Deposit*100>=price*p.Deposit,'INSUFFICIENT_DEPOSIT')
        t.Principal=B.int(price-t.Deposit)
    else
        check(t.Deposit==0 and not d.Merchant)
        t.Principal=B.int(d.Principal)
    end
    check(t.Principal>=p.Minimum and t.Principal<=t.AvailableCredit,'CREDIT_LIMIT_EXCEEDED')
    t.Schedule,t.TotalInterest=schedule(t,t.Principal,os.time())
    t.TotalRepayable=t.Principal+t.TotalInterest
    if p.MaxInstalment then
        check(t.Schedule[1].Principal+t.Schedule[1].Interest<=p.MaxInstalment,'UNAFFORDABLE')
    end
    t.GraceDays,t.DefaultDays=B.policy.Lending.GraceDays,B.policy.Lending.DefaultDays
    if not preview then
        t.Id=MySQL.scalar.await('SELECT UUID()')
        t.Expires=os.time()+B.policy.Lending.QuoteSeconds
        quotes[t.Id]={terms=t,resource=r,request=d}
    end
    return t
end
local function authorized(src,subject,permission)
    local c=EWE.Services.char(src)
    if not c then return false end
    if subject=='character:'..c then return true end
    local job=subject:match('^business:(.+)') or subject:match('^government:(.+)')
    return job and B.jobLoanRights(c,job)[permission or 'ApplyLoans']
end
local function accept(src,id)
    local v=check(quotes[id],'QUOTE_EXPIRED')
    check(not v.accepted,'ALREADY_ACCEPTED')
    check(v.terms.Expires>=os.time() and authorized(src,v.terms.Subject),'DENIED')
    v.accepted=EWE.Services.char(src)
    v.src=src
    return true
end
-- A dealership UI can send consent directly from the borrower's client.
RegisterNetEvent('ewe:banking:acceptQuote',function(id)
    local src=source
    if type(id)~='string' or not quotes[id] then return end
    local ok=B.run(accept,src,id)
    if ok then B.notify('quoteAccepted',{QuoteId=id,Source=src}) end
end)
local function loan(id)
    local row=check(MySQL.single.await('SELECT * FROM ewe_bank_loans WHERE id=?',{B.label(id,36)}),'NO_LOAN')
    row.terms=json.decode(row.terms)
    return row
end
local function issue(d,r)
    local v=check(quotes[d.QuoteId],'QUOTE_EXPIRED')
    local t=v.terms
    check(v.resource==r and v.accepted and authorized(v.src,t.Subject)
        and EWE.Services.char(v.src)==v.accepted,'DENIED')
    check(t.Expires>=os.time(),'QUOTE_EXPIRED')
    local fresh=quote(v.request,r,true)
    check(t.Principal==fresh.Principal and fresh.Rate==t.Rate and fresh.Reserve==t.Reserve
        and t.Interval==fresh.Interval and t.Currency==fresh.Currency and t.Lender==fresh.Lender,'QUOTE_CHANGED')
    local ref=B.label(d.Reference,128)
    check(not MySQL.scalar.await('SELECT id FROM ewe_bank_loans WHERE provider=? AND reference_key=?',{r,ref}),'DUPLICATE')
    local code=t.Currency
    local repay=B.account(d.RepaymentAccount,code,t.Subject)
    if repay.owner_type~='character' then
        local rights=EWE.Finance.rights(repay,v.accepted)
        check(rights.ApplyLoans and rights.Transfer,'DENIED')
    end
    if v.request.RepaymentAccount then check(v.request.RepaymentAccount==repay.id,'QUOTE_CHANGED') end
    local dest=B.account(d.DestinationAccount or repay.id,code,t.Merchant or t.Subject)
    if v.request.DestinationAccount then check(v.request.DestinationAccount==dest.id,'QUOTE_CHANGED') end
    check(dest.id~=t.Reserve and repay.id~=t.Reserve)
    check(t.Merchant==fresh.Merchant,'QUOTE_CHANGED')
    local legs={}
    if t.Deposit>0 then
        local deposit=B.account(d.DepositAccount or repay.id,code,t.Subject)
        check(EWE.Finance.rights(deposit,v.accepted).Transfer,'DENIED')
        legs[1]={from=deposit.id,to=dest.id,value=t.Deposit,action='purchase_deposit',Actor=v.accepted,
            Description='Purchase deposit',Reference='deposit-'..t.Id}
    end
    legs[#legs+1]={from=t.Reserve,to=dest.id,value=t.Principal,action='loan_issue',Actor=v.accepted,
        Description=loanDescription(t.Product,'finance'),Reference='loan-'..t.Id}
    t.Metadata,t.DestinationAccount,t.OriginResource=d.Metadata or {},dest.id,r
    t.OriginalRepaymentNumber=MySQL.scalar.await('SELECT public_number FROM ewe_bank_numbers WHERE token=?',{repay.account_number})
    t.LenderName=B.policy.Banks[t.Lender].Name
    t.MerchantName=B.merchantName(t.Merchant)
    t.Start=os.time()
    t.Schedule=schedule(t,t.Principal,t.Start)
    t.Index,t.PeriodStart=1,t.Start
    local save=q([[INSERT INTO ewe_bank_loans
        (id,borrower,merchant,provider,reference_key,product,lender,currency,repayment,principal,outstanding,status,next_due,terms)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,'active',?,?)]],t.Id,t.Subject,t.Merchant or '',r,ref,t.Product,t.Lender,
        code,repay.id,t.Principal,t.Principal,t.Schedule[1].Due,json.encode(t))
    local changes={save}
    t.LoanAccountNumber=B.stageLoanAccount(t,changes)
    B.commit(code,legs,changes)
    t.LoanAccountId=B.loanAccount(t.Id).id
    t.RepaymentAccount=repay.id
    quotes[t.Id]=nil
    B.notify('loanCreated',t)
    return t
end
local function accrual(a,now)
    local t=a.terms
    local elapsed=math.max(0,math.min(now,a.next_due)-t.PeriodStart)
    -- Carry the fractional numerator across partial payments.
    local divisor=3650000*day
    local rate=a.outstanding*t.Rate
    -- Split before multiplying by seconds to keep intermediates inside int64.
    local numerator=(t.Fraction or 0)+(rate%3650000)*elapsed
    local whole=(rate//3650000)*elapsed
    numerator=numerator+(whole%day)*3650000
    return whole//day+numerator//divisor,numerator%divisor
end
-- Activity is a breakdown of existing simple interest, never another debit.
-- Subtract cumulative values so fractional cents survive every posting boundary.
local function postingInterval()
    return B.policy.Lending.InterestPosting.IntervalHours*3600
end
-- Interest staging lists contain only these inserts. Limit the number of
-- placeholders per statement even during multi-day recovery.
local function addPosting(changes,...)
    local row=changes[#changes]
    if not row or #row.values>=7*64 then
        changes[#changes+1]=q([[INSERT INTO ewe_loan_interest
            (loan_id,period_start,period_end,principal,rate,amount,posted_at) VALUES(?,?,?,?,?,?,?)]],...)
    else
        row.query=row.query..', (?,?,?,?,?,?,?)'
        local args={...}
        table.move(args,1,#args,#row.values+1,row.values)
    end
end
local function stagePeriods(a,start,now,changes,payment)
    local t=a.terms
    local stop=math.min(now,a.next_due)
    local interval=postingInterval()
    local boundary=t.Start+((start-t.Start)//interval+1)*interval
    local previous=accrual(a,start)
    while start<stop do
        local finish=math.min(stop,boundary)
        local posted=finish
        if finish<boundary and finish<a.next_due then
            if not payment then break end
            if not B.policy.Lending.InterestPosting[payment] then posted=boundary end
        end
        local total=accrual(a,finish)
        addPosting(changes,a.id,start,finish,a.outstanding,t.Rate,total-previous,posted)
        previous,start,boundary=total,finish,boundary+interval
    end
    return start
end
-- Rebuild completed periods from stored payments when an agreement has no
-- activity yet. Only persist a reconstruction that reconciles to the cent.
local function pastPeriods(a,changes)
    local t=a.terms
    local state={Start=t.Start,PeriodStart=t.Start,Rate=t.Rate}
    local replay={id=a.id,terms=state,outstanding=a.principal}
    local history,index,owed={},1,0
    for _,p in ipairs(MySQL.query.await([[SELECT issued,principal,interest FROM ewe_bank_loan_payments
        WHERE loan_id=? ORDER BY id]],{a.id})) do
        if not t.Schedule[index] then return end
        replay.next_due=t.Schedule[index].Due
        stagePeriods(replay,state.PeriodStart,p.issued,history,'PostOnRepayment')
        local earned,fraction=accrual(replay,p.issued)
        owed=owed+earned-p.interest
        replay.outstanding=replay.outstanding-p.principal
        state.PeriodStart,state.Fraction=math.min(p.issued,replay.next_due),fraction
        if p.issued>=replay.next_due then index=index+1 end
    end
    if replay.outstanding==a.outstanding and owed==a.accrued and state.PeriodStart==t.PeriodStart then
        for _,row in ipairs(history) do changes[#changes+1]=row end
    end
end
local function stageInterest(a,now,changes,payment,loaded)
    local last=a.last_period
    if not loaded then last=MySQL.scalar.await('SELECT MAX(period_end) FROM ewe_loan_interest WHERE loan_id=?',{a.id}) end
    if not last and a.terms.PeriodStart>a.terms.Start then pastPeriods(a,changes) end
    if a.status=='paid' then return end
    local start=math.max(a.terms.PeriodStart,last or 0)
    return stagePeriods(a,start,now,changes,payment)
end
local function postInterest(a,now)
    local changes={}
    local start=stageInterest(a,now,changes)
    if #changes>0 then EWE.Services.commit(changes) end
    return start
end
local function interestHistory(a,now)
    local start=postInterest(a,now)
    local rows=MySQL.query.await([[SELECT period_start,period_end,principal,rate,amount,posted_at
        FROM ewe_loan_interest WHERE loan_id=? AND amount>0 ORDER BY period_end DESC]],{a.id})
    for _,row in ipairs(rows) do row.pending=row.posted_at>now end
    if start then
        local amount=accrual(a,now)-accrual(a,start)
        if amount>0 then
            table.insert(rows,1,{period_start=start,period_end=now,principal=a.outstanding,
                rate=a.terms.Rate,amount=amount,pending=true})
        end
    end
    return rows
end
B.export('GetLoanInterest',function(d) return interestHistory(loan(d.Id),os.time()) end)

-- Use the same fractional carry and principal caps as scheduled collection.
local function projectedSchedule(a)
    local rows,t={},a.terms
    if a.status=='paid' then return rows end
    local state={PeriodStart=t.PeriodStart,Fraction=t.Fraction,Rate=t.Rate}
    local future={terms=state,outstanding=a.outstanding}
    for i=t.Index,#t.Schedule do
        local row=t.Schedule[i]
        future.next_due=row.Due
        local interest,fraction=accrual(future,row.Due)
        local principal=math.min(future.outstanding,row.Principal)
        rows[#rows+1]={Due=row.Due,Principal=principal,Interest=interest+(i==t.Index and a.accrued or 0)}
        future.outstanding=future.outstanding-principal
        if future.outstanding==0 then break end
        state.PeriodStart,state.Fraction=row.Due,fraction
    end
    return rows
end
local function settleAmount(a)
    local interest=accrual(a,os.time())
    return a.outstanding+a.accrued+interest
end
B.readLoan,B.settlement,B.accrual=loan,settleAmount,accrual
local function repay(a,n,ref,automatic,source,actor,description,provider)
    check(a.status~='paid','ALREADY_PAID')
    B.label(ref,128)
    local now,t=os.time(),a.terms
    local due=t.Schedule[t.Index]
    local earned,fraction=accrual(a,now)
    local owed=a.accrued+earned
    local minimum=math.min(a.outstanding,due.Principal)+owed
    if automatic then n=minimum
    elseif B.policy.Lending.Accounts.AllowAdditionalRepayments==false then
        check(n==a.outstanding+owed or (now>=a.next_due and n==minimum),'DENIED')
    end
    B.int(n)
    check(n<=a.outstanding+owed,'OVERPAYMENT')
    if now>=a.next_due then check(n>=minimum,'BELOW_INSTALMENT') end
    local interest=math.min(n,owed)
    local principal=n-interest
    local remaining=a.outstanding-principal
    local status,nextDue=a.status,a.next_due
    local postings={}
    stageInterest(a,now,postings,remaining==0 and 'PostOnSettlement' or 'PostOnRepayment')
    t.PeriodStart,t.Fraction=math.min(now,a.next_due),fraction
    local event
    if remaining==0 then
        status='paid'
        t.SettledAt=now
        if now>=t.Start+day and a.status=='active' and now<=a.next_due+t.GraceDays*day then event='loan_completed' end
    elseif now>=a.next_due then
        if a.status=='active' and now<=a.next_due+t.GraceDays*day then event='loan_repayment' end
        t.Index=t.Index+1
        nextDue=t.Schedule[t.Index].Due
        status='active'
    end
    check(not MySQL.scalar.await('SELECT 1 FROM ewe_bank_loan_payments WHERE loan_id=? AND reference_key=?',{a.id,ref}),'DUPLICATE')
    local changes={
        q([[UPDATE ewe_bank_loans SET status=?,outstanding=?,accrued=?,next_due=?,terms=? WHERE id=?]],
            status,remaining,owed-interest,nextDue,json.encode(t),a.id),
        q('INSERT INTO ewe_bank_loan_payments(loan_id,reference_key,principal,interest,issued) VALUES(?,?,?,?,?)',
            a.id,ref,principal,interest,now)}
    local credit
    if event then
        changes[3],credit=B.credit(a.borrower,B.provider,'paid-'..a.id..'-'..a.next_due,event,
            B.policy.Credit.Events[event].Points,event:gsub('_',' '),true)
    end
    for _,posting in ipairs(postings) do changes[#changes+1]=posting end
    source=source or a.repayment
    changes[#changes+1]=q([[INSERT INTO ewe_loan_payment_details(payment_id,source_account,actor,automatic,remaining)
        SELECT id,?,?,?,? FROM ewe_bank_loan_payments WHERE loan_id=? AND reference_key=?]],
        source,actor or 0,automatic and 1 or 0,remaining,a.id,ref)
    if status=='paid' then
        if B.policy.Lending.InterestPosting.PostOnSettlement then
            changes[#changes+1]=q('UPDATE ewe_loan_interest SET posted_at=? WHERE loan_id=? AND posted_at>?',now,a.id,now)
        end
        changes[#changes+1]=q([[UPDATE ewe_financial_accounts SET status='closed'
            WHERE account_type='loan' AND account_number=?]],a.id)
    end
    local payment={from=source,to=t.Reserve,value=n,action='loan_payment',Actor=actor,provider=provider,
        Reference=provider and ref or MySQL.scalar.await('SELECT UUID()'),
        Description=description or loanDescription(t.Product,'repayment'),Metadata={loan=a.id,principal=principal,interest=interest}}
    B.commit(a.currency,{payment},changes)
    if credit then B.notify('creditChanged',credit) end
    local result={Id=a.id,Amount=n,Outstanding=remaining,Status=status,Reference=ref}
    B.notify('loanPayment',result)
    if status=='paid' then B.notify('loanSettled',t) end
    return result
end
B.repay=repay
local function process(id)
    local a=loan(id)
    local now=os.time()
    if a.status=='paid' then return end
    if a.status=='defaulted' or now<a.next_due then return postInterest(a,now) end
    -- Successful collection already stages all interest in its own transaction.
    local ok,reason=pcall(repay,a,nil,'auto-'..a.next_due,true)
    if ok then return end
    if reason~='INSUFFICIENT_FUNDS' and reason~='ACCOUNT_LOCKED' then error(reason,0) end
    a=loan(id)
    postInterest(a,now)
    local late=(now-a.next_due)//day
    local default=late>=a.terms.DefaultDays
    if not default and (late<a.terms.GraceDays or a.status=='overdue') then return end
    local state=default and 'defaulted' or 'overdue'
    local event=default and 'loan_defaulted' or 'loan_missed'
    local row,credit=B.credit(a.borrower,B.provider,state..'-'..id..'-'..a.next_due,event,
        B.policy.Credit.Events[event].Points,event:gsub('_',' '),true)
    B.commit(a.currency,{}, {q('UPDATE ewe_bank_loans SET status=? WHERE id=?',state,id),row})
    B.notify('creditChanged',credit)
    B.notify(default and 'loanDefaulted' or 'loanOverdue',a.terms)
end
-- Re-read each small batch under the writer gate. A player may have made
-- a payment between detection and admission. Never reuse the initial balances.
local function postBatch(ids)
    local marks=('?,'):rep(#ids):sub(1,-2)
    local sql=[[SELECT l.id,l.next_due,l.status,l.terms,l.outstanding,l.principal,l.accrued,
        (SELECT MAX(i.period_end) FROM ewe_loan_interest i WHERE i.loan_id=l.id) AS last_period
        FROM ewe_bank_loans l WHERE l.status<>'paid' AND l.id IN (]]..marks..')'
    local changes={}
    for _,a in ipairs(MySQL.query.await(sql,ids)) do
        a.terms=json.decode(a.terms)
        stageInterest(a,os.time(),changes,nil,true)
    end
    if #changes>0 then EWE.Services.commit(changes) end
end
local function serviceLoan(id)
    local ok,err=B.run(process,id)
    if not ok then print('Loan '..id..': '..err) end
    Wait(0)
end
local function flushInterest(ids)
    if #ids==0 then return end
    local ok,err=B.run(postBatch,ids)
    if not ok then
        print('Interest batch failed: '..tostring(err))
        for _,id in ipairs(ids) do serviceLoan(id) end
    end
    Wait(0)
end
function B.processLoans()
    for id,v in pairs(quotes) do if v.terms.Expires<os.time() then quotes[id]=nil end end
    local now,interval=os.time(),postingInterval()
    -- Select only loans due for collection or with an unrecorded posting boundary.
    local pending={}
    for _,row in ipairs(MySQL.query.await([[SELECT id,next_due,status FROM (
        SELECT l.id,l.status,l.next_due,CAST(JSON_EXTRACT(l.terms,'$.Start') AS SIGNED) AS issued,
            COALESCE((SELECT MAX(i.period_end) FROM ewe_loan_interest i WHERE i.loan_id=l.id),
                CAST(JSON_EXTRACT(l.terms,'$.PeriodStart') AS SIGNED)) AS last_end
        FROM ewe_bank_loans l WHERE l.status<>'paid'
    ) loans WHERE (status<>'defaulted' AND next_due<=?)
        OR (last_end<next_due AND LEAST(next_due,issued+(((last_end-issued) DIV ?)+1)*?)<=?)
        ORDER BY next_due]],{now,interval,interval,now})) do
        if row.next_due<=now and row.status~='defaulted' then
            serviceLoan(row.id)
        else
            pending[#pending+1]=row.id
            if #pending==16 then flushInterest(pending) pending={} end
        end
    end
    flushInterest(pending)
end
local function list(subject,merchant)
    local field=merchant and 'merchant' or 'borrower'
    return MySQL.query.await('SELECT id,borrower,merchant,product,lender,currency,principal,outstanding,repayment,status,next_due FROM ewe_bank_loans WHERE '..field..'=? ORDER BY next_due DESC',{subject})
end
B.export('CheckLoanEligibility',eligibility)
B.export('GetBorrowingCapacity',eligibility)
B.export('GetLoanProducts',function() return B.policy.Lending.Products end)
B.export('GetLoanOffers',function(d,r)
    local offers={}
    for bank in pairs(B.policy.Banks) do
        d.Lender=bank
        local ok,t=pcall(quote,d,r,true)
        if ok then offers[bank]=t else offers[bank]={Eligible=false,Reason=t} end
    end
    return offers
end)
B.export('GetLoanQuote',quote)
B.export('CreateLoan',issue)
B.export('GetLoan',function(d) return loan(d.Id) end)
B.export('GetLoanByReference',function(d,r)
    local id=check(MySQL.scalar.await('SELECT id FROM ewe_bank_loans WHERE provider=? AND reference_key=?',
        {r,B.label(d.Reference,128)}),'NO_LOAN')
    return loan(id)
end)
B.export('GetBorrowerLoans',function(d) return list(B.subject(d)) end)
B.export('GetMerchantLoans',function(d) return list(B.subject({Subject=d.Merchant}),true) end)
B.export('GetLoanBalance',function(d) return loan(d.Id).outstanding end)
B.export('GetSettlementQuote',function(d) return settleAmount(loan(d.Id)) end)
B.export('GetRepaymentSchedule',function(d) return loan(d.Id).terms.Schedule end)
local function payments(id)
    return MySQL.query.await([[SELECT p.*,d.source_account,d.actor,d.automatic,d.remaining
        FROM ewe_bank_loan_payments p JOIN ewe_loan_payment_details d ON d.payment_id=p.id
        WHERE p.loan_id=? ORDER BY p.id DESC]],{id})
end
B.export('GetLoanPayments',function(d) return payments(d.Id) end)
exports('GetLoanByAccount',function(id)
    local a=EWE.Finance.account(id)
    if a and a.account_type=='loan' then return loan(a.account_number) end
end)
local function externalPayment(d,settle)
    local a=loan(d.Id)
    local source=B.paymentSource(a,d.SourceAccount or a.repayment)
    return repay(a,settle and settleAmount(a) or d.Amount,d.Reference,false,source.id)
end
B.export('MakeLoanRepayment',function(d) return externalPayment(d,false) end)
B.export('SettleLoan',function(d) return externalPayment(d,true) end)

B.loanPayments,B.interestHistory,B.projectedSchedule=payments,interestHistory,projectedSchedule
function B.loanRequest(src,char,d,place)
    local subject='character:'..char
    local r=B.provider
    if d.job then
        subject=B.subject({Subject={Type=d.ownerType,Id=d.job}})
        check(authorized(src,subject,'ViewLoans'),'DENIED')
    end
    if d.action=='credit' or d.action=='timeline' or d.action=='loans' then
        return B.reportRequest(subject,char,d,place)
    elseif d.action=='quote' then
        local a=EWE.Finance.account(d.id)
        check(a and a.owner_type..':'..a.owner_id==subject and EWE.Finance.rights(a,char).ApplyLoans,'DENIED')
        B.account(d.id,a.currency,subject)
        local product=d.job and 'business' or 'personal'
        return quote({Subject={Type=a.owner_type,Id=d.job or char},Currency=a.currency,Lender=place.Bank,Branch=place.Branch,
            RepaymentAccount=d.id,Product=product,Principal=tonumber(EWE.Finance.parse(a.currency,d.amount) or ''),TermDays=d.term},r)
    elseif d.action=='borrow' then
        local v=check(quotes[d.quote],'QUOTE_EXPIRED')
        check(v.resource==r and v.terms.Subject==subject,'DENIED')
        accept(src,d.quote)
        return issue({QuoteId=d.quote,RepaymentAccount=d.id,Reference=d.quote},r)
    end
    local a=loan(d.loan)
    check(a.borrower==subject,'DENIED')
    if d.job then check(B.canAccessLoan(a,char,'ViewLoans'),'DENIED') end
    if d.action=='relink' then return B.setRepayment(char,a,d.from) end
    if d.action=='loan' then
        local statement=B.loanStatement(a)
        statement.canRepay=a.status~='paid' and B.canAccessLoan(a,char,'RepayLoans')
        statement.canPay=statement.canRepay and B.policy.Lending.Accounts.AllowAdditionalRepayments~=false
        return statement
    end
    check(d.action=='repay','INVALID')
    local n=d.settle and settleAmount(a) or tonumber(EWE.Finance.parse(a.currency,d.amount) or '')
    if d.settle then check(n==d.confirmedAmount,'QUOTE_CHANGED') end
    local source=B.paymentSource(a,d.from or a.repayment,char)
    return repay(a,n,'manual-'..B.label(d.ref),false,source.id,char)
end

EWE.Services.actorExport('BankLoanRequest',function(r,src,d,branch)
    B.check(B.policy and B.policy.Provider==r,'DENIED')
    if d.action~='credit' and d.action~='timeline' and d.action~='loans' then EWE.Services.requireExclusive() end
    return B.loanRequest(src,EWE.Services.char(src),d,branch)
end,function(d)
    if type(d)=='table' and (d.action=='credit' or d.action=='timeline' or d.action=='loans') then
        return EWE.Services.read()
    end
end)
