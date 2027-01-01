EWE.Bank={provider=GetCurrentResourceName()}
local B=EWE.Bank
function B.check(v,reason)
    if not v then error(reason or 'INVALID',0) end
    return v
end
function B.label(v,n)
    return B.check(type(v)=='string' and #v<=(n or 64) and v:find('%S') and not v:find('%c')) and v
end
function B.int(n,min,max)
    B.check(math.type(n)=='integer' and n>=(min or 1) and n<=(max or 10000000000),'INVALID_AMOUNT')
    return n
end
function B.query(sql,...) return {query=sql,values={...}} end
function B.commit(code,legs,queries)
    EWE.Finance.commitBankEntries(code,legs,queries)
end
function B.subject(d)
    local s=d.Subject or d.Borrower or {Type='character',Id=d.CharacterId}
    if s.Type=='character' then
        B.check(MySQL.scalar.await('SELECT id FROM ewe_characters WHERE id=? AND deleted_at IS NULL',{B.int(s.Id)}),'NO_CHARACTER')
    else
        local job=EWE.Jobs.jobs[s.Id]
        B.check(job and not job.Archived and (s.Type=='business' or s.Type=='government')
            and (job.BankOwnerType or (job.Type=='government' and 'government' or 'business'))==s.Type,'INVALID_BUSINESS')
    end
    return s.Type..':'..s.Id
end
function B.account(id,code,subject)
    local a=EWE.Finance.account(id)
    B.check(a and a.status=='active' and B.policy.Currencies[a.currency] and a.currency==code
        and (a.account_type=='personal' or a.account_type=='savings' or a.account_type=='business' or a.account_type=='government')
        and (not subject or a.owner_type..':'..a.owner_id==subject),'INVALID_ACCOUNT')
    return a
end
-- Share the ledger writer with salaries, account management, and loan issuance.
function B.run(fn,...)
    if not B.policy then return false,'BANKING_NOT_READY' end
    return EWE.Services.run(fn,...)
end
function B.export(name,fn,readOnly)
    exports(name,function(data)
        if not B.policy then return false,'BANKING_NOT_READY' end
        local run=readOnly and EWE.Services.runRead or EWE.Services.run
        return run(fn,data or {},GetInvokingResource())
    end)
end
function B.notify(name,data)
    SetTimeout(0,function() TriggerEvent('ewe:banking:'..name,data) end)
end
local function accountId(value)
    if type(value)~='string' or #value>40 or value:find('[^%d %-]') then return end
    return MySQL.scalar.await([[SELECT a.id FROM ewe_bank_numbers n JOIN ewe_financial_accounts a ON a.account_number=n.token
        WHERE n.digits=? AND a.status='active']],{(value:gsub('%D',''))})
end

exports('ResolveBankNumber',accountId)
exports('GetBankAccountNumber',function(id)
    return MySQL.scalar.await([[SELECT n.public_number FROM ewe_bank_numbers n
        JOIN ewe_financial_accounts a ON a.account_number=n.token WHERE a.id=?]],{id})
end)
exports('BankContacts',function(char)
    local invites,recipients
    invites=MySQL.query.await([[SELECT i.account_id,i.inviter,i.permissions,a.label,a.currency FROM ewe_bank_invites i
                JOIN ewe_financial_accounts a ON a.id=i.account_id WHERE i.character_id=? AND a.status='active']],{char})
    local outgoing=MySQL.query.await([[SELECT i.account_id,i.character_id,i.permissions,a.label,a.currency
        FROM ewe_bank_invites i JOIN ewe_financial_accounts a ON a.id=i.account_id
        WHERE i.inviter=? AND a.status='active']],{char})
    for _,list in ipairs({invites,outgoing}) do
        for _,v in ipairs(list) do v.permissions=json.decode(v.permissions) v.owner=v.permissions.CoOwner==true end
    end
    recipients=MySQL.query.await([[SELECT r.label,r.account_id,n.public_number AS number,a.currency FROM ewe_bank_recipients r
                JOIN ewe_financial_accounts a ON a.id=r.account_id JOIN ewe_bank_numbers n ON n.token=a.account_number
                WHERE r.character_id=? AND a.status='active']],{char})
    return {invites=invites,outgoing=outgoing,recipients=recipients}
end)
EWE.Services.actorExport('CancelBankInvite',function(_,src,id,target)
    local char=EWE.Services.char(src)
    B.check(MySQL.update.await([[DELETE FROM ewe_bank_invites
        WHERE account_id=? AND character_id=? AND inviter=?]],{id,target,char})==1,'NO_INVITE')
    return true
end)
EWE.Services.actorExport('SaveBankRecipient',function(_,src,d)
    local char=EWE.Services.char(src)
    local target=accountId(d.target)
    if not target then error('INVALID_ACCOUNT_NUMBER',0) end
    if d.remove then
        MySQL.update.await('DELETE FROM ewe_bank_recipients WHERE character_id=? AND account_id=?',{char,target})
    elseif type(d.label)=='string' and #d.label<=64 and d.label:find('%S') then
        MySQL.update.await([[INSERT INTO ewe_bank_recipients VALUES(?,?,?) ON DUPLICATE KEY UPDATE label=VALUES(label)]],{char,target,d.label})
    else error('INVALID',0) end
    return true
end)
exports('BankPendingInvites',function(id)
    return MySQL.query.await('SELECT character_id FROM ewe_bank_invites WHERE account_id=?',{id})
end)

-- Validate the economic settings before replacing a running policy or its snapshot.
function B.validate(p)
    local int=B.int
    local l,c=p.Lending,p.Credit
    int(c.Start,c.Min,c.Max)
    int(c.DailyGain,0)
    int(c.MonthlyGain,0)
    for _,key in ipairs({'loan_completed','loan_repayment','loan_defaulted','loan_missed'}) do
        B.check(c.Events[key],'MISSING_CREDIT_EVENT')
    end
    for _,rule in pairs(c.Events) do
        int(rule.Points,-550,550)
        if rule.CooldownDays then int(rule.CooldownDays,0,3650) end
    end
    B.check(type(l.Accounts)=='table','INVALID_LOAN_ACCOUNTS')
    B.check(type(l.InterestPosting)=='table','INVALID_INTEREST_POSTING')
    local posting=l.InterestPosting
    int(posting.IntervalHours,1,8760)
    B.check(type(posting.PostOnRepayment)=='boolean' and type(posting.PostOnSettlement)=='boolean','INVALID_INTEREST_POSTING')
    int(l.QuoteSeconds,1,86400)
    int(l.GraceDays,0,365)
    int(l.DefaultDays,l.GraceDays+1,3650)
    local previous=c.Max+1
    for _,tier in ipairs(l.Tiers) do
        int(tier.Score,c.Min,previous-1)
        int(tier.Limit)
        int(tier.Rate,0,10000)
        previous=tier.Score
    end
    B.check(previous==c.Min,'INVALID_TIER')
    B.check(l.Products.personal and l.Products.business,'MISSING_PRODUCTS')
    for _,product in pairs(l.Products) do
        int(product.Minimum)
        int(product.Maximum,product.Minimum)
        int(product.Score,c.Min,c.Max)
        int(product.Deposit,0,99)
        int(product.MaxActive)
        int(product.Interval,1,365)
        if product.MaxInstalment then int(product.MaxInstalment) end
        B.check(#product.Terms>0,'INVALID_TERM')
        for _,term in ipairs(product.Terms) do int(term,1,3650) end
    end
    for _,weight in pairs(l.ExposurePercent) do
        int(weight,1,1000000)
    end
    for code,currency in pairs(p.Currencies) do
        B.check(currency.Loans==nil or type(currency.Loans)=='boolean','INVALID_LOAN_FLAG')
        B.check(not currency.Loans or l.ExposurePercent[code],'MISSING_LOAN_EXPOSURE')
        local rate=p.Interest[code]
        if rate then
            int(rate.Rate,0,10000)
            int(rate.Minimum,0)
            int(rate.Maximum,rate.Minimum)
        end
    end
    int(p.ATM.MaxWithdrawal)
    int(p.ATM.DailyWithdrawalLimit)
    for _,a in ipairs(MySQL.query.await("SELECT DISTINCT currency FROM ewe_bank_loans WHERE status<>'paid'")) do
        B.check(p.Currencies[a.currency] and l.ExposurePercent[a.currency],'ACTIVE_LOANS')
    end
end
