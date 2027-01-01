local B=EWE.Bank
local day=86400
-- Integrate the capped balance over each completed UTC day. A deposit just before
-- midnight only earns for the seconds it was actually present.
local function accrue(a)
    local p=B.policy.Interest[a.currency]
    local current=EWE.Finance.account(a.id)
    if not current or current.status~='active' or not p then return end
    local finish=a.period_end+day
    local start=a.period_end
    local balance=tonumber(MySQL.scalar.await([[SELECT CAST(e.resulting_balance AS CHAR)
        FROM ewe_transaction_entries e JOIN ewe_transactions t ON t.id=e.transaction_id
        WHERE e.account_id=? AND t.created_at<FROM_UNIXTIME(?) ORDER BY e.id DESC LIMIT 1]],{a.id,start})) or 0
    local rows=MySQL.query.await([[SELECT UNIX_TIMESTAMP(t.created_at) AS stamp,CAST(e.resulting_balance AS CHAR) AS balance
        FROM ewe_transaction_entries e JOIN ewe_transactions t ON t.id=e.transaction_id
        WHERE e.account_id=? AND t.created_at>=FROM_UNIXTIME(?) AND t.created_at<FROM_UNIXTIME(?)
        ORDER BY t.created_at,e.id]],{a.id,start,finish})
    local weighted=0
    rows[#rows+1]={stamp=finish,balance='0'}
    for _,row in ipairs(rows) do
        if balance>=p.Minimum then weighted=weighted+math.min(balance,p.Maximum)*(row.stamp-start) end
        start,balance=row.stamp,tonumber(row.balance)
    end
    local divisor=3650000*day
    local value=weighted*p.Rate+a.carry
    local n=value//divisor
    local legs={}
    if n>0 then
        legs[1]={from=p.Source,to=a.id,value=n,Reference='interest-'..a.id..'-'..finish,
            Description='Savings interest',action='interest'}
    end
    B.commit(a.currency,legs,{B.query('UPDATE ewe_bank_interest SET period_end=?,carry=? WHERE account_id=?',
        finish,value%divisor,a.id)})
end
function B.processInterest()
    if not B.policy.Interest.Enabled then return end
    local today=os.time()//day*day
    for kind,enabled in pairs(B.policy.Interest.Types) do
        if enabled then
            MySQL.update.await([[INSERT IGNORE INTO ewe_bank_interest SELECT id,?,0 FROM ewe_financial_accounts
                WHERE account_type=? AND status='active']],{today,kind})
        end
    end
    MySQL.update.await([[UPDATE ewe_bank_interest i JOIN ewe_financial_accounts a ON a.id=i.account_id
        SET i.period_end=? WHERE a.status<>'active' AND i.period_end<?]],{today,today})
    for _,a in ipairs(MySQL.query.await([[SELECT a.id,a.currency,a.account_type,i.period_end,i.carry
        FROM ewe_bank_interest i JOIN ewe_financial_accounts a ON a.id=i.account_id
        WHERE a.status='active' AND i.period_end<?]],{today})) do
        if B.policy.Interest.Types[a.account_type] and B.policy.Interest[a.currency] and B.policy.Currencies[a.currency] then
            local ok,err=B.run(accrue,a)
            if not ok then print('Interest account '..a.id..': '..err) end
            Wait(0)
        end
    end
end
CreateThread(function()
    while not B.policy or not EWE.Services.ready do Wait(200) end
    while true do
        for index,fn in ipairs({B.processInterest,B.processLoans}) do
            local start=GetGameTimer()
            local ok,err=pcall(fn)
            EWE.Services.recordPass(index==1 and 'interest' or 'loans',GetGameTimer()-start)
            if not ok then print('Bank scheduler: '..tostring(err)) end
        end
        Wait(60000)
    end
end)
