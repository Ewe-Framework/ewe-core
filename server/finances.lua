local S,J=EWE.Services,EWE.Jobs
local banking
local physicalItems={}
local q,check=S.query,S.check
local F,units,types={},{},{}
EWE.Finance=F
local default
local N=EWE.BankNumbers
local bankTypes={personal=true,savings=true,joint=true,business=true,government=true}
local function supported(a)
    return banking and a and bankTypes[a.account_type] and banking.Currencies[a.currency]
        and units[a.currency].Provider==banking.Provider
end
local function organisation(j)
    if j then return j.BankOwnerType or (j.Type=='government' and 'government' or 'business') end
end
local function currency(code)
    return check(units[code],'UNKNOWN_CURRENCY')
end
local function register(resource,key,data,isType,staged)
    local list=isType and types or units
    check(type(data)=='table' and S.label(data.Title))
    check(not list[key] or list[key].Provider==resource,'CONFLICT')
    if isType then
        check(S.name(key))
    else
        check(type(key)=='string' and key:match('^[A-Z][A-Z0-9_]*$') and #key<=16)
        check(math.type(data.Decimals)=='integer' and data.Decimals>=0 and data.Decimals<=30)
        check(not list[key] or list[key].Decimals==data.Decimals,'PRECISION_LOCKED')
    end
    data.Provider=resource
    local tableName=isType and 'ewe_account_types(name' or 'ewe_currencies(code'
    local sql='INSERT INTO '..tableName..',provider,definition) VALUES(?,?,?) ON DUPLICATE KEY UPDATE provider=VALUES(provider),definition=VALUES(definition)'
    if staged then
        staged[#staged+1]=q(sql,key,resource,json.encode(data))
        return
    end
    MySQL.query.await(sql,{key,resource,json.encode(data)})
    list[key]=data
end
function F.start()
    for _,r in ipairs(MySQL.query.await('SELECT * FROM ewe_currencies')) do units[r.code]=json.decode(r.definition) end
    for _,r in ipairs(MySQL.query.await('SELECT * FROM ewe_account_types')) do types[r.name]=json.decode(r.definition) end
    for _,name in ipairs({'personal','savings','joint','business','government','loan','crypto','system'}) do
        register('ewe-core',name,{Title=name},true)
    end
    local snapshot=MySQL.scalar.await('SELECT definition FROM ewe_bank_policy WHERE id=1')
    if snapshot then F.configure(json.decode(snapshot),true) end
end
S.export('RegisterCurrency',function(r,key,data)
    register(r,key,data,false)
end)
S.export('RegisterPhysicalCurrency',function(r,code,item)
    check(currency(code).Provider==r,'CONFLICT')
    check(type(item)=='table' and S.label(item.Item) and S.id(item.Value))
    for other,entry in pairs(physicalItems) do
        check(other==code or entry.Item~=item.Item,'ITEM_CONFLICT')
    end
    physicalItems[code]={Item=item.Item,Value=item.Value,Provider=r}
end)
AddEventHandler('onResourceStop',function(resource)
    if banking and banking.Provider==resource then return end
    for code,item in pairs(physicalItems) do
        if item.Provider==resource then physicalItems[code]=nil end
    end
end)
S.export('RegisterAccountType',function(r,key,data) register(r,key,data,true) end)
exports('GetAccountTypes',function() return types end)
exports('GetDefaultCurrency',function() return default end)
exports('GetCurrency',function(code) return units[code] end)
exports('GetCurrencies',function() return units end)
exports('CurrencyExists',function(code) return units[code]~=nil end)

-- Use canonical minor-unit strings, including across the Lua/JS boundary.
local function amount(n,allowZero)
    if math.type(n)=='integer' then n=tostring(n) end
    check(type(n)=='string' and #n<=60 and (n:match('^[1-9]%d*$') or (allowZero and n=='0')),'INVALID_AMOUNT')
    return n
end
function F.configure(policy,restore)
    local r='ewe-banking'
    check(type(policy)=='table' and S.label(policy.DefaultAccountName,80))
    check(policy.Currencies[policy.DefaultCurrency] and policy.Currencies[policy.DefaultCurrency].Open~=false,'UNKNOWN_CURRENCY')
    for _,key in ipairs({'MaxPersonalAccounts','MaxJointAccounts','AccountOpeningFee','StartingBalance'}) do
        check(math.type(policy[key])=='integer' and policy[key]>=0)
    end
    check(type(policy.AllowAccountRenaming)=='boolean' and type(policy.AllowAccountClosing)=='boolean')
    local items,changes={},{}
    for code,entry in pairs(physicalItems) do if entry.Provider~=r then items[code]=entry end end
    for code,data in pairs(policy.Currencies) do
        if restore then check(currency(code).Provider==r,'CONFLICT')
        else register(r,code,data,false,changes) end
        local cash=data.Cash
        if cash then
            check(S.label(cash.Item) and S.id(cash.Value))
            for _,entry in pairs(items) do check(entry.Item~=cash.Item,'ITEM_CONFLICT') end
            items[code]={Item=cash.Item,Value=cash.Value,Provider=r}
        end
    end
    EWE.Bank.validate(policy)
    policy.Provider=r
    if not restore then
        N.start(policy,changes)
        changes[#changes+1]=q([[INSERT INTO ewe_bank_policy VALUES(1,?) ON DUPLICATE KEY UPDATE definition=VALUES(definition)]],json.encode(policy))
        S.commit(changes)
        for code,data in pairs(policy.Currencies) do units[code]=data end
    end
    physicalItems=items
    default,banking,F.default,EWE.Bank.policy=policy.DefaultCurrency,policy,policy.DefaultCurrency,policy
    for _,j in pairs(J.jobs) do
        local ok,reason=pcall(F.provision,j)
        if not ok then print(('Bank setup for %s failed (%s)'):format(j.Name,reason)) end
    end
end
S.export('RegisterBankingProvider',function(r,policy)
    check(r=='ewe-banking','DENIED')
    F.configure(policy,false)
    SetTimeout(0,F.setupPlayers)
end)
exports('BankingReady',function() return S.ready and banking~=nil end)
local function bankPolicy()
    return check(banking,'BANKING_NOT_READY')
end
local function compare(a,b)
    if #a~=#b then return #a<#b end
    return a<b
end
local function calculate(a,b,subtract)
    if subtract then check(not compare(a,b),'INSUFFICIENT_FUNDS') end
    local digits,carry='',0
    for i=0,math.max(#a,#b)-1 do
        local x=(i<#a and a:byte(#a-i) or 48)-48
        local y=(i<#b and b:byte(#b-i) or 48)-48
        local n=x+(subtract and -y or y)+carry
        digits=tostring(n%10)..digits
        carry=n//10
    end
    if carry>0 then digits='1'..digits end
    return amount(digits:gsub('^0+',''):match('.+') or '0',true)
end
local function format(code,value)
    local c=currency(code)
    local n=amount(value,true)
    if c.Decimals>0 then
        n=string.rep('0',math.max(0,c.Decimals+1-#n))..n
        n=n:sub(1,-c.Decimals-1)..'.'..n:sub(-c.Decimals)
    end
    local symbol=c.Symbol or code
    return c.SymbolPosition=='after' and n..' '..symbol or symbol..n
end
F.format=format
exports('FormatMoney',format)
function F.parse(code,text)
    if type(text)~='string' or #text>62 or not units[code] then return end
    local whole,fraction=text:match('^(%d+)%.?(%d*)$')
    local decimals=units[code].Decimals
    if not whole or #fraction>decimals then return end
    local n=(whole..fraction..string.rep('0',decimals-#fraction)):gsub('^0+','')
    if #n>0 and #n<=60 then return n end
end
exports('ParseMoney',F.parse)

local accountColumns=[[SELECT id,account_number,owner_type,owner_id,account_type,currency,label,
    CAST(balance AS CHAR) AS balance,status,metadata]]
local selectAccount=accountColumns..' FROM ewe_financial_accounts '
local selectPublic=accountColumns..[[,
    (SELECT n.public_number FROM ewe_bank_numbers n WHERE n.token=ewe_financial_accounts.account_number) AS number
    FROM ewe_financial_accounts ]]
local function account(id)
    if not S.id(id) then return end
    local a=MySQL.single.await(selectAccount..'WHERE id=?',{id})
    if a then a.metadata=json.decode(a.metadata) or {} end
    return a
end
local function defaultId(id,code)
    if not default or not S.id(id) or (code and code~=default) then return end
    return MySQL.scalar.await([[SELECT d.account_id FROM ewe_financial_defaults d JOIN ewe_financial_accounts a ON a.id=d.account_id
        WHERE d.character_id=? AND d.currency=? AND a.currency=d.currency AND a.owner_type='character'
        AND a.owner_id=? AND a.account_type IN ('personal','savings') AND a.status<>'closed']],{id,default,tostring(id)})
end
local function owned(a,id)
    return a.owner_type=='character' and a.owner_id==tostring(id)
end
local keys={ViewLoans=true,RepayLoans=true,ApplyLoans=true,ManagePermissions=true,ManageLoans=true,ViewBalance=true,ViewTransactions=true,Deposit=true,Withdraw=true,Transfer=true,ManageMembers=true,ManageAccount=true,CloseAccount=true}
local function rights(a,id,archive)
    if not id or not a or (a.status=='closed' and not archive) then return {} end
    if a.account_type=='loan' then return EWE.Bank.loanRights(a,id) end
    if owned(a,id) then return keys end
    if a.owner_type=='business' or a.owner_type=='government' then
        if organisation(J.jobs[a.owner_id])~=a.owner_type or not J.has(id,a.owner_id) then return {} end
        local p={}
        local manager=J.has(id,a.owner_id,'ManageFunds')
        for _,key in ipairs({'ViewBalance','ViewTransactions','Deposit','Withdraw','Transfer','ManageAccount','CloseAccount','ManagePermissions','ManageLoans','ViewLoans','RepayLoans','ApplyLoans'}) do
            p[key]=manager or J.has(id,a.owner_id,'Bank'..key)
        end
        p.ViewLoans=p.ViewLoans or p.ManageLoans or p.RepayLoans or p.ApplyLoans
        local override=MySQL.scalar.await('SELECT permissions FROM ewe_financial_members WHERE account_id=? AND character_id=?',{a.id,id})
        if override and not manager then
            for k,v in pairs(json.decode(override)) do p[k]=p[k] and v==true end
        end
        return p
    end
    local row=MySQL.scalar.await('SELECT permissions FROM ewe_financial_members WHERE account_id=? AND character_id=?',{a.id,id})
    local p=row and json.decode(row) or {}
    if p.CoOwner then return keys end
    return p
end
local function uuid() return MySQL.scalar.await('SELECT UUID()') end
-- Stage business accounts with the job and founder. IDs resolve after commit.
function F.business(j,queries)
    local policy=bankPolicy()
    local org=organisation(j)
    check(policy.OrganisationLimits[org] and #j.BusinessAccounts<=policy.OrganisationLimits[org],'ACCOUNT_LIMIT')
    for _,kind in ipairs(j.BusinessAccounts) do
        check(S.label(kind,24))
        local token=uuid()
        N.stage(policy,queries,token,org,j.Name)
        queries[#queries+1]=q([[INSERT INTO ewe_financial_accounts(account_number,owner_type,owner_id,account_type,currency,label,metadata)
            VALUES(?,?,?,?,?,?,?)]],token,org,j.Name,org,default,j.Title:sub(1,48)..' / '..kind,json.encode({purpose=kind}))
    end
end
function F.provision(j)
    if j.Archived or not j.BusinessAccounts then return end
    if MySQL.scalar.await('SELECT 1 FROM ewe_financial_accounts WHERE owner_type=? AND owner_id=? LIMIT 1',{organisation(j),j.Name}) then return end
    local queries={}
    F.business(j,queries)
    if #queries>0 then S.commit(queries) end
end
local function create(data,primary)
    local owner,kind,code=data.Owner,data.Type,data.Currency or default
    currency(code)
    check(types[kind] and S.label(data.Name,80) and owner and S.name(owner.Type))
    if owner.Type=='character' then check(S.exists(owner.Id),'NO_CHARACTER') end
    local id=tostring(owner.Id)
    check(owner.Id and S.label(id))
    local number=uuid()
    local queries={q([[INSERT INTO ewe_financial_accounts(account_number,owner_type,owner_id,account_type,currency,label,metadata)
        VALUES(?,?,?,?,?,?,?)]],number,owner.Type,id,kind,code,data.Name,json.encode(data.Metadata or {}))}
    if bankTypes[kind] then
        local policy=bankPolicy()
        check(policy.Currencies[code] and policy.Currencies[code].Open~=false,'UNKNOWN_CURRENCY')
        N.stage(policy,queries,number,owner.Type,id,kind=='joint',data.Bank,data.Branch)
    end
    if primary then
        queries[#queries+1]=q('INSERT INTO ewe_financial_defaults(character_id,currency,account_id) VALUES(?,?,LAST_INSERT_ID()) ON DUPLICATE KEY UPDATE account_id=VALUES(account_id)',owner.Id,code)
    end
    if data.charge then data.charge(queries) else S.commit(queries) end
    return MySQL.scalar.await('SELECT id FROM ewe_financial_accounts WHERE account_number=?',{number})
end
local function ensure(id,code)
    check(bankPolicy() and (not code or code==default),'FOREIGN_DEFAULT')
    local existing=defaultId(id,code)
    if existing then return existing end
    return create({Name=bankPolicy().DefaultAccountName,Currency=code,Type='personal',Owner={Type='character',Id=id}},true)
end
S.export('CreateAccount',function(r,data)
    check(data.Type~='loan','DENIED')
    if data.Type=='personal' or data.Type=='joint' or data.Type=='savings' then
        check(data.Owner.Type=='character','DENIED')
    elseif data.Type=='crypto' then
        check(data.Owner.Type=='character' and currency(data.Currency).Provider==r,'DENIED')
        local existing=MySQL.scalar.await([[SELECT id FROM ewe_financial_accounts WHERE owner_type='character'
            AND owner_id=? AND currency=? AND account_type='crypto' AND status<>'closed']],{tostring(data.Owner.Id),data.Currency})
        if existing then return existing end
    elseif data.Type=='business' or data.Type=='government' then
        local j=J.jobs[data.Owner.Id]
        check(data.Owner.Type==data.Type and organisation(j)==data.Type and j.Provider==r,'DENIED')
    end
    data.charge=nil
    return create(data)
end)
F.account,F.rights=account,rights
exports('GetAccount',account)
exports('GetAccountBalance',function(id) local a=account(id) return a and a.balance end)
exports('GetDefaultAccount',defaultId)
exports('GetAccounts',function(kind,id)
    return MySQL.query.await(selectAccount.."WHERE owner_type=? AND owner_id=? AND status<>'closed'",{kind,tostring(id)})
end)
exports('HasAccountPermission',function(id,char,key) return keys[key] and rights(account(id),char)[key]==true or false end)
exports('GetAccessibleAccounts',function(src)
    local char=S.char(src)
    if not char then return {} end
    local args={tostring(char),char}
    local where="(owner_type='character' AND owner_id=?) OR id IN (SELECT account_id FROM ewe_financial_members WHERE character_id=?)"
    for name in pairs(J.jobs) do
        if J.has(char,name,'ManageFunds') or J.has(char,name,'BankViewBalance') or EWE.Bank.jobLoanRights(char,name).ViewLoans then
            where=where.." OR (owner_type IN ('business','government') AND owner_id=?)"
            args[#args+1]=name
        end
    end
    if not banking then return {} end
    local list={}
    local primary={}
    for _,v in ipairs(MySQL.query.await('SELECT account_id FROM ewe_financial_defaults WHERE character_id=? AND currency=?',{char,default})) do primary[v.account_id]=true end
    local links={}
    for _,row in ipairs(MySQL.query.await([[SELECT l.repayment,a.id,a.label FROM ewe_bank_loans l
        JOIN ewe_financial_accounts a ON a.account_number=l.id AND a.account_type='loan'
        WHERE l.status<>'paid' AND l.repayment IN (SELECT id FROM ewe_financial_accounts WHERE ]]..where..')',args)) do
        links[row.repayment]=links[row.repayment] or {}
        links[row.repayment][#links[row.repayment]+1]=row
    end
    for _,a in ipairs(MySQL.query.await(selectPublic.."WHERE status<>'closed' AND ("..where..') ORDER BY id',args)) do
        a.permissions=rights(a,char)
        a.metadata=nil
        a.physical=physicalItems[a.currency]~=nil and EWE.Inventory~=nil
        if a.account_type=='loan' and a.permissions.ViewLoans then
            if EWE.Bank.decorateLoan(a,char) then list[#list+1]=a end
        elseif supported(a) and a.permissions.ViewBalance then
            if links[a.id] then
                a.linkedLoans=a.permissions.ViewLoans and links[a.id] or {}
                a.linkedCount=#links[a.id]
            end
            if a.permissions==keys then
                a.permissions={}
                for key,value in pairs(keys) do a.permissions[key]=value end
            end
            for _,key in ipairs({'Transfer','Deposit','Withdraw'}) do
                if banking.Currencies[a.currency][key]==false then a.permissions[key]=false end
            end
            a.canDefault=owned(a,char) and a.currency==default and (a.account_type=='personal' or a.account_type=='savings')
            a.formatted=format(a.currency,a.balance)
            a.primary=primary[a.id]==true
            list[#list+1]=a
        end
    end
    return list
end)
local function cashItem(code)
    check(EWE.Inventory,'NO_INVENTORY')
    return check(physicalItems[code],'NO_CASH')
end
local function pay(resource,from,to,value,d,action,options)
    options=options or {}
    local physical,extra,batch=options.physical,options.extra,options.batch
    local n=amount(value)
    if type(d)=='string' then d={Description=d} end
    d=d or {}
    local a=options.source or (from and check(account(from),'NO_ACCOUNT'))
    local b=options.destination or (to and check(account(to),'NO_ACCOUNT'))
    -- A liability can never receive spendable funds or fund a debit.
    check((not a or a.account_type~='loan') and (not b or b.account_type~='loan'),'LOAN_ACCOUNT')
    check((a or b or physical) and (not a or not b or a.id~=b.id))
    local code=(a or b) and (a or b).currency or physical.code
    if a and b then
        check(a.currency==b.currency,'CURRENCY_MISMATCH')
        check(currency(code).Transferable~=false,'NOT_TRANSFERABLE')
    end
    local tx=uuid()
    local ref=d.Reference or tx
    check(S.label(ref,128) and S.label(d.Description or action,160))
    if MySQL.scalar.await('SELECT id FROM ewe_transactions WHERE provider=? AND reference_key=?',{resource,ref}) then
        error('DUPLICATE',0)
    end
    local char=d.Actor or 0
    local details=d.Metadata or {}
    if physical then
        details.cash={character=char,received=physical.receive==true}
    end
    local queries={q([[INSERT INTO ewe_transactions(id,provider,reference_key,actor,action_name,currency,amount,description,metadata)
        VALUES(?,?,?,?,?,?,?,?,?)]],tx,resource,ref,char,action,code,n,d.Description or action,json.encode(details))}
    local changes={}
    local function stage(acc,debit)
        check(acc.status=='active','ACCOUNT_LOCKED')
        if batch then
            check(supported(acc) and acc.currency==batch.code,'CURRENCY_MISMATCH')
            acc.balance=batch.balances[acc.id] or acc.balance
        end
        local after=calculate(acc.balance,n,debit)
        if batch then batch.balances[acc.id]=after end
        queries[#queries+1]=q('UPDATE ewe_financial_accounts SET balance=? WHERE id=?',after,acc.id)
        queries[#queries+1]=q('INSERT INTO ewe_transaction_entries(transaction_id,account_id,previous_balance,resulting_balance) VALUES(?,?,?,?)',
            tx,acc.id,acc.balance,after)
        changes[#changes+1]={account=acc.id,character=acc.owner_type=='character' and tonumber(acc.owner_id) or nil,
            label=acc.label,amount=n,debit=debit,previous=acc.balance,balance=after,currency=code,transaction=tx}
    end
    if a then stage(a,true) end
    if b then stage(b,false) end
    if b and b.account_type=='joint' then
        queries[#queries+1]=q('DELETE FROM ewe_bank_close_votes WHERE account_id=?',b.id)
    end
    for _,entry in ipairs(extra or {}) do queries[#queries+1]=entry end
    if batch then
        for _,entry in ipairs(queries) do batch.queries[#batch.queries+1]=entry end
    elseif physical then
        local item=cashItem(code)
        local units=tonumber(n)
        check(math.type(units)=='integer' and units%item.Value==0,'CASH_DENOMINATION')
        check(S.char(physical.src)==char,'STALE')
        local ok,err=exports[EWE.Inventory]:CommitCash(physical.src,char,item.Item,
            (physical.receive and 1 or -1)*(units//item.Value),queries,tx)
        check(ok,err or 'CASH_FAILED')
    else
        S.commit(queries)
    end
    local function notify()
        for _,change in ipairs(changes) do TriggerEvent('ewe:money:balanceChanged',change) end
        TriggerEvent('ewe:money:transaction',{id=tx,from=from,to=to,actor=char,action=action,currency=code,amount=n,reference=ref})
    end
    if batch then batch.events[#batch.events+1]=notify else SetTimeout(0,notify) end
    return tx
end
-- Internal only. Loan state, score and all money movements share one SQL transaction.
function F.commitBankEntries(code,entries,queries)
    local r=GetCurrentResourceName()
    check(bankPolicy().Currencies[code],'DENIED')
    local batch={code=code,balances={},events={},queries=queries}
    for _,entry in ipairs(entries) do
        pay(entry.provider or r,entry.from,entry.to,entry.value,entry,entry.action,{batch=batch})
    end
    S.commit(batch.queries)
    for _,notify in ipairs(batch.events) do SetTimeout(0,notify) end
end
local function singleAccount(id) return S.accounts(id) end
S.export('CreditAccount',function(r,id,n,d) return pay(r,nil,id,n,d,'credit') end,singleAccount)
S.export('DebitAccount',function(r,id,n,d) return pay(r,id,nil,n,d,'debit') end,singleAccount)
S.export('TransferMoney',function(r,a,b,n,d)
    check(S.id(a) and S.id(b))
    local target=account(b)
    if target and target.account_type=='loan' then
        S.requireExclusive()
        return EWE.Bank.transferToLoan(r,account(a),target,n,d or {})
    end
    return pay(r,a,b,n,d,'transfer',{destination=target})
end,S.accounts)

local function money(src,kind,code)
    code=code or default
    local id=S.char(src)
    if not id then return end
    if kind=='cash' then
        local item=physicalItems[code]
        if not item or not EWE.Inventory then return end
        local qty=exports[EWE.Inventory]:GetItemCount(src,item.Item,nil,'pockets')
        return qty and tostring(qty*item.Value)
    elseif kind=='bank' then
        local a=account(defaultId(id,code))
        if a and a.status=='active' then return a.balance end
    end
end
exports('GetMoney',money)
exports('HasMoney',function(src,kind,n,code)
    local balance=money(src,kind,code)
    local ok,value=pcall(amount,n)
    return ok and balance~=nil and not compare(balance,value)
end)
local function modify(add)
    return function(r,src,kind,n,d,code)
        local id=check(S.char(src),'NOT_READY')
        code=code or default
        d=type(d)=='string' and {Description=d} or d or {}
        d.Actor=id
        local action=add and 'credit' or 'debit'
        if kind=='cash' then return pay(r,nil,nil,n,d,action,{physical={src=src,receive=add,code=code}}) end
        check(kind=='bank')
        local bank=ensure(id,code)
        return pay(r,not add and bank or nil,add and bank or nil,n,d,action)
    end
end
S.actorExport('AddMoney',modify(true))
S.actorExport('RemoveMoney',modify(false))

local function requireAccess(src,id,key)
    local actor=check(S.char(src),'NOT_READY')
    local a=check(account(id),'NO_ACCOUNT')
    check(supported(a),'DENIED')
    local access=rights(a,actor)
    check(access[key] and S.char(src)==actor,'DENIED')
    return actor,a,access
end
S.actorExport('BankPayment',function(r,src,action,id,target,n,reference,description,atm)
    check(action=='Transfer' or action=='Deposit' or action=='Withdraw')
    local char,a,access=requireAccess(src,id,action)
    check(bankPolicy().Currencies[a.currency][action]~=false,'DENIED')
    local destination=action=='Transfer' and account(target)
    if action=='Transfer' then
        check(supported(destination) or (destination and destination.account_type=='loan'),'INVALID_ACCOUNT_NUMBER')
    end
    local d={Actor=char,Reference=reference,Description=description}
    if atm then
        check(action=='Withdraw' and not compare(tostring(banking.ATM.MaxWithdrawal),amount(n)),'LIMIT')
        local spent=MySQL.scalar.await([[SELECT CAST(COALESCE(SUM(amount),0) AS CHAR) FROM ewe_transactions
            WHERE actor=? AND action_name='Withdraw' AND currency=? AND created_at>=CURRENT_DATE
            AND JSON_EXTRACT(metadata,'$.atm')=true]],{char,a.currency})
        check(not compare(tostring(banking.ATM.DailyWithdrawalLimit),calculate(spent,amount(n))),'LIMIT')
        d.Metadata={atm=true}
    end
    local limit=access['Daily'..(action=='Withdraw' and 'Withdrawal' or action)]
    if limit then
        local spent=MySQL.scalar.await([[SELECT CAST(COALESCE(SUM(t.amount),0) AS CHAR)
            FROM ewe_transaction_entries e JOIN ewe_transactions t ON t.id=e.transaction_id
            WHERE e.account_id=? AND t.actor=? AND t.action_name=? AND t.created_at>=CURRENT_DATE]],{id,char,action})
        check(not compare(amount(limit,true),calculate(spent,amount(n))),'LIMIT')
    end
    if action=='Transfer' then
        check(S.id(target))
        if destination.account_type=='loan' then
            S.requireExclusive()
            return EWE.Bank.transferToLoan(r,a,destination,n,d,char)
        end
        return pay(r,id,target,n,d,action,{source=a,destination=destination})
    elseif action=='Deposit' then
        return pay(r,nil,id,n,d,action,{destination=a,physical={src=src}})
    end
    return pay(r,id,nil,n,d,action,{source=a,physical={src=src,receive=true}})
end,function(action,id,target)
    if action=='Transfer' then return S.accounts(id,target) end
end)
local statement=[[SELECT t.id,t.actor,
    NULLIF(TRIM(CONCAT_WS(' ',JSON_UNQUOTE(JSON_EXTRACT(c.identity_data,'$.first')),
        JSON_UNQUOTE(JSON_EXTRACT(c.identity_data,'$.last')))),'') AS actorName,t.action_name,t.description,t.currency,CAST(t.amount AS CHAR) AS amount,
    t.provider,t.reference_key,DATE_FORMAT(t.created_at,'%Y-%m-%d %H:%i') AS issued,e.account_id,
    CAST(e.previous_balance AS CHAR) AS previous_balance,CAST(e.resulting_balance AS CHAR) AS resulting_balance
    FROM ewe_transactions t LEFT JOIN ewe_transaction_entries e ON t.id=e.transaction_id
    LEFT JOIN ewe_characters c ON c.id=t.actor ]]
exports('GetTransactions',function(id,page)
    return MySQL.query.await(statement..'WHERE e.account_id=? ORDER BY e.id DESC LIMIT 25 OFFSET ?', {id,math.max(0,math.tointeger(page) or 0)*25})
end)
exports('GetTransaction',function(id) return MySQL.query.await(statement..'WHERE t.id=?',{id}) end)
S.actorExport('SetDefaultAccount',function(_,src,id)
    local char,a=requireAccess(src,id,'ManageAccount')
    check(supported(a) and owned(a,char) and a.status=='active' and a.currency==default and (a.account_type=='personal' or a.account_type=='savings'),'DENIED')
    MySQL.query.await([[INSERT INTO ewe_financial_defaults(character_id,currency,account_id) VALUES(?,?,?)
        ON DUPLICATE KEY UPDATE account_id=VALUES(account_id)]],{char,a.currency,id})
end)
local function canOpen(char,j)
    return J.has(char,j.Name,'ManageFunds') or J.has(char,j.Name,'BankCreateAccount')
end
exports('BankOrganisations',function(char)
    local out={}
    for name,j in pairs(J.jobs) do
        if canOpen(char,j) then out[#out+1]={name=name,title=j.Title,kind=organisation(j)} end
    end
    return out
end)
S.actorExport('OpenBankAccount',function(r,src,kind,label,code,bank,branch,job)
    local policy=bankPolicy()
    local char=check(S.char(src))
    check(S.label(label,80) and policy.Currencies[code])
    local owner={Type='character',Id=char}
    local count,max
    if job then
        local j=check(J.jobs[job])
        check(canOpen(char,j),'DENIED')
        kind=organisation(j)
        owner={Type=kind,Id=job}
        max=policy.OrganisationLimits[kind]
        count=MySQL.scalar.await([[SELECT COUNT(*) FROM ewe_financial_accounts WHERE owner_type=? AND owner_id=? AND account_type<>'loan' AND status<>'closed']],{kind,job})
    else
        check(kind=='personal' or kind=='savings' or kind=='joint')
        local joint=kind=='joint'
        max=joint and policy.MaxJointAccounts or policy.MaxPersonalAccounts
        count=MySQL.scalar.await([[SELECT COUNT(*) FROM ewe_financial_accounts WHERE owner_type='character'
            AND owner_id=? AND account_type IN ('personal','savings','joint') AND (account_type='joint')=? AND status<>'closed']],{tostring(char),joint})
    end
    check(count<max,'ACCOUNT_LIMIT')
    local data={Name=label,Type=kind,Owner=owner,Currency=code,Bank=bank,Branch=branch}
    if policy.AccountOpeningFee>0 then
        data.charge=function(queries)
            pay(r,check(defaultId(char)),nil,policy.AccountOpeningFee,{Actor=char},'opening_fee',{extra=queries})
        end
    end
    return create(data)
end)
S.actorExport('RenameAccount',function(_,src,id,label)
    local a=account(id)
    if a and a.account_type=='loan' then
        check(rights(a,S.char(src)).ManageAccount and EWE.Bank.canAccessLoan(EWE.Bank.readLoan(a.account_number),S.char(src),'ManageLoans'),'DENIED')
    else requireAccess(src,id,'ManageAccount') end
    check(bankPolicy().AllowAccountRenaming and S.label(label,80))
    MySQL.update.await('UPDATE ewe_financial_accounts SET label=? WHERE id=?',{label,id})
end)
S.export('FreezeAccount',function(_,id,reason)
    check(reason==false or S.label(reason,160))
    local a=check(account(id))
    check(a.status~='closed' and a.account_type~='loan')
    a.metadata.freezeReason=reason or nil
    MySQL.update.await('UPDATE ewe_financial_accounts SET status=?,metadata=? WHERE id=?',
        {reason and 'frozen' or 'active',json.encode(a.metadata),id})
end)
local function members(id)
    return MySQL.query.await('SELECT character_id,permissions FROM ewe_financial_members WHERE account_id=?',{id})
end
local function resetVotes(id)
    return q('DELETE FROM ewe_bank_close_votes WHERE account_id=?',id)
end
local function canClose(src,id)
    local actor,a=requireAccess(src,id,'CloseAccount')
    check(bankPolicy().AllowAccountClosing and a.status=='active' and a.balance=='0'
        and not (owned(a,actor) and defaultId(actor,a.currency)==id),'CANNOT_CLOSE')
    for _,brand in pairs(banking.Banks) do
        for _,reserve in pairs(brand.Reserves or {}) do check(reserve~=id,'CANNOT_CLOSE') end
    end
    for code in pairs(banking.Currencies) do
        check(not banking.Interest[code] or banking.Interest[code].Source~=id,'CANNOT_CLOSE')
    end
    check(a.metadata.purpose~='Payroll' and not MySQL.scalar.await(
        "SELECT 1 FROM ewe_bank_loans WHERE repayment=? AND status<>'paid' LIMIT 1",{id}),'CANNOT_CLOSE')
    return actor,a
end
S.actorExport('CanCloseAccount',function(_,src,id)
    canClose(src,id)
    return true
end)
S.actorExport('CloseAccount',function(_,src,id)
    local actor,a=canClose(src,id)
    if a.account_type=='joint' then
        MySQL.update.await('INSERT IGNORE INTO ewe_bank_close_votes VALUES(?,?)',{id,actor})
        local owners={tonumber(a.owner_id)}
        for _,m in ipairs(members(id)) do
            if json.decode(m.permissions).CoOwner then owners[#owners+1]=m.character_id end
        end
        for _,owner in ipairs(owners) do
            if not MySQL.scalar.await('SELECT 1 FROM ewe_bank_close_votes WHERE account_id=? AND character_id=?',{id,owner}) then return 'PENDING' end
        end
    end
    S.commit({q("UPDATE ewe_financial_accounts SET status='closed' WHERE id=?",id),
        q('DELETE FROM ewe_bank_invites WHERE account_id=?',id),resetVotes(id)})
end)
local function grant(id,target,p)
    return q([[INSERT INTO ewe_financial_members VALUES(?,?,?)
        ON DUPLICATE KEY UPDATE permissions=VALUES(permissions)]],id,target,json.encode(p))
end
local function cancel(id,target)
    return q('DELETE FROM ewe_bank_invites WHERE account_id=? AND character_id=?',id,target)
end
S.actorExport('ShareBankAccount',function(r,src,id,target,p)
    local actor,a=requireAccess(src,id,'ManagePermissions')
    check(S.exists(target) and target~=actor and a.status=='active','DENIED')
    if p then
        check(type(p)=='table','INVALID_PERMISSIONS')
        for key,value in pairs(p) do
            if key=='DailyWithdrawal' or key=='DailyTransfer' then amount(value)
            else check((keys[key] or key=='CoOwner') and type(value)=='boolean','INVALID_PERMISSIONS') end
        end
        if a.account_type=='joint' then
            check(not p.CloseAccount and not p.ManageMembers and not p.ManagePermissions,'DENIED')
        end
    end
    local old=rights(a,target)
    local changes={cancel(id,target)}
    if a.account_type=='joint' then
        check(not owned(a,target) and not old.CloseAccount,'DENIED')
        if p then
            if not old.ViewBalance or p.CoOwner then
                changes[#changes+1]=q('INSERT INTO ewe_bank_invites VALUES(?,?,?,?)',id,target,actor,json.encode(p))
            else changes[#changes+1]=grant(id,target,p) end
        end
    else
        check((a.owner_type=='business' or a.owner_type=='government') and J.has(target,a.owner_id),'DENIED')
        if p then changes[#changes+1]=grant(id,target,p) end
    end
    if not p then changes[#changes+1]=q('DELETE FROM ewe_financial_members WHERE account_id=? AND character_id=?',id,target) end
    S.commit(changes)
end)
S.actorExport('AnswerBankInvite',function(r,src,id,accept)
    local char=check(S.char(src))
    local a=account(id)
    check(supported(a) and a.status=='active' and a.account_type=='joint','DENIED')
    local invite=check(MySQL.single.await('SELECT * FROM ewe_bank_invites WHERE account_id=? AND character_id=?',{id,char}),'NO_INVITE')
    local changes={cancel(id,char)}
    if accept then
        check(rights(a,invite.inviter).ManageMembers and not rights(a,char).CloseAccount,'DENIED')
        changes[2]=grant(id,char,json.decode(invite.permissions))
        changes[3]=resetVotes(id)
    end
    S.commit(changes)
end)
S.actorExport('LeaveJointAccount',function(_,src,id)
    local actor,a=requireAccess(src,id,'ViewBalance')
    check(a.account_type=='joint' and a.status=='active','DENIED')
    local changes={resetVotes(id),q('DELETE FROM ewe_bank_invites WHERE account_id=? AND inviter=?',id,actor)}
    if owned(a,actor) then
        local successor
        for _,m in ipairs(members(id)) do
            if json.decode(m.permissions).CoOwner then successor=m.character_id break end
        end
        check(successor,'LAST_OWNER')
        changes[#changes+1]=q('UPDATE ewe_financial_accounts SET owner_id=? WHERE id=?',tostring(successor),id)
        actor=successor
    end
    changes[#changes+1]=q('DELETE FROM ewe_financial_members WHERE account_id=? AND character_id=?',id,actor)
    S.commit(changes)
end)
exports('GetAccountMembers',function(id)
    return MySQL.query.await('SELECT character_id,permissions FROM ewe_financial_members WHERE account_id=?',{id})
end)
-- Character setup remains available while the teller/ATM interface is offline.
local function setupAccount(r,src)
    local policy=bankPolicy()
    local id=check(S.char(src),'NOT_READY')
    local bank=ensure(id,default)
    if policy.StartingBalance>0 then
        local ref='initial-'..id
        local paid=MySQL.scalar.await([[SELECT id FROM ewe_transactions
            WHERE actor=? AND action_name='starting_balance' AND reference_key=? LIMIT 1]],{id,ref})
        if not paid then
            pay(r,nil,bank,policy.StartingBalance,{Reference=ref,Actor=id},'starting_balance')
        end
    end
    return bank
end
S.actorExport('EnsureDefaultAccount',setupAccount)
local function setupPlayer(src)
    if not banking or not S.char(src) then return end
    local ok,err=S.run(setupAccount,'ewe-core',src)
    if not ok then print(('Account setup failed for %s (%s)'):format(src,err)) end
end
function F.setupPlayers()
    for _,src in ipairs(GetPlayers()) do setupPlayer(tonumber(src)) end
end
AddEventHandler('ewe:player:ready',setupPlayer)

S.export('PaySalary',function(resource,name,id,period)
    bankPolicy()
    local j=check(J.jobs[name])
    local e=check(J.employees[name][id])
    local salary=check(j.Roles[e.Role].Salary)
    check(salary.Enabled and J.has(id,name,nil,salary.RequireDuty) and S.online(id),'INELIGIBLE')
    check(S.id(period) and period<=os.time())
    local source
    if salary.PaymentSource~='system' then
        check(salary.PaymentSource~='custom','CUSTOM')
        source=j.PayrollAccount
        if not source then
            source=MySQL.scalar.await([[SELECT id FROM ewe_financial_accounts WHERE owner_type=? AND status='active'
                AND owner_id=? AND JSON_UNQUOTE(JSON_EXTRACT(metadata,'$.purpose'))='Payroll' LIMIT 1]],{salary.PaymentSource,name})
        end
        check(source,'NO_PAYROLL_ACCOUNT')
        local a=check(account(source))
        check(a.owner_type==salary.PaymentSource and a.owner_id==name,'DENIED')
    end
    local target=ensure(id,salary.Currency)
    local reference=('pay-%s-%d-%d'):format(name,id,period)
    return pay(resource,source,target,salary.Amount,{Actor=id,Description=j.Title..' salary',Reference=reference},'salary')
end)
