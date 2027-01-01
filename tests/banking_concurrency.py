"""Interleave real banking calls at each SQL await using the isolated MariaDB fixture.
This tests correctness under contention. It does not model FXServer tick latency.
"""
from banking_fixture import seed_players, c, lua

seed_players(range(101,401))
lua.execute("""
local ids={}
for i=101,400 do
    EWE.Sessions[i]={state='ready',current={id=i,citizenId=core:GetCitizenIDByCharacterID(i)}}
    ids[i]=expect(core:EnsureDefaultAccount(i))
    expect(core:CreditAccount(ids[i],1000))
end
-- Model suspension before each DB operation and at promise waits.
local timers={}
promise={new=function()
    return {resolve=function(self,v) assert(self.value==nil) self.value=v end}
end}
Citizen={Await=function(p)
    while p.value==nil do coroutine.yield() end
    return p.value
end}
function SetTimeout(ms,cb)
    if ms==0 then cb() else timers[#timers+1]=cb end
end
for _,api in pairs(MySQL) do
    local call=api.await
    api.await=function(...)
        if coroutine.isyieldable() then coroutine.yield() end
        return call(...)
    end
end
local function step(co)
    local ok,err=coroutine.resume(co)
    assert(ok,err)
end
local function burst(n,fn)
    local work={}
    for i=1,n do work[i]=coroutine.create(function() fn(i) end) end
    for round=1,5000 do
        for i=#work,1,-1 do
            step(work[i])
            if coroutine.status(work[i])=='dead' then table.remove(work,i) end
        end
        if #work==0 then break end
    end
    local stats=core:GetServiceMetrics()
    assert(#work==0 and stats.running==0 and stats.queued==0)
    for _,timer in ipairs(timers) do timer() end
    timers={}
end
for _,n in ipairs({100,200,300}) do
    burst(n,function(i)
        local src=i+100
        local target=i<=n/2 and src+n/2 or src-n/2
        expect(bank.BankPayment(src,'Transfer',ids[src],ids[target],100,'race-'..n..'-'..i))
    end)
    for i=101,100+n do assert(core:GetAccountBalance(ids[i])=='1000') end
    burst(n,function(i)
        if i%3==0 then
            assert(expect(bank.BankLoanRequest(i+100,{action='credit'},{Bank='fleeca'})).active==0)
        elseif i%3==1 then
            expect(bank.CreditAccount(ids[i+100],1))
        else
            expect(EWE.Services.run(function()
                assert(core:GetServiceMetrics().running==1)
                coroutine.yield()
                assert(core:GetServiceMetrics().running==1)
            end))
        end
    end)
    for i=1,n do
        if i%3==1 then expect(core:DebitAccount(ids[i+100],1)) end
    end
    local stats=core:GetServiceMetrics()
    assert(stats.peak==stats.parallelism and stats.timeouts==0)
    print(n..' concurrent coroutine requests passed, peak admitted '..stats.peak)
end
local joint=expect(core:OpenBankAccount(101,'joint','Pool','NZD'))
expect(core:ShareBankAccount(101,joint,102,{CoOwner=true}))
expect(core:AnswerBankInvite(102,joint,true))
expect(core:CreditAccount(joint,100))
local wins=0
burst(2,function(i)
    local ok,err=bank.BankPayment(100+i,'Transfer',joint,ids[100+i],80,'joint-'..i)
    if ok then wins=wins+1 else assert(err=='INSUFFICIENT_FUNDS',err) end
end)
assert(wins==1 and core:GetAccountBalance(joint)=='20')
assert(tonumber(core:GetAccountBalance(ids[101]))+tonumber(core:GetAccountBalance(ids[102]))==2080)
local quote=expect(bank.GetLoanQuote({CharacterId=103,Product='personal',Principal=100000,TermDays=30}))
source=103
events['ewe:banking:acceptQuote'](quote.Id)
local loan=expect(bank.CreateLoan({QuoteId=quote.Id,RepaymentAccount=ids[103],Reference='contention'}))
wins=0
burst(2,function(i)
    local ok=bank.BankPayment(103,'Transfer',ids[103],loan.LoanAccountId,100000,'settle-'..i)
    if ok then wins=wins+1 end
end)
assert(wins==1 and #expect(bank.GetLoanPayments({Id=quote.Id}))==1)
assert(core:GetAccountBalance(ids[103])=='1000')
local paused=coroutine.create(function() expect(EWE.Services.run(function() coroutine.yield() end)) end)
step(paused)
local stale=coroutine.create(function()
    local ok,reason=bank.BankPayment(104,'Transfer',ids[104],ids[105],100,'stale')
    assert(not ok and reason=='STALE')
end)
step(stale)
EWE.Sessions[104]={state='ready',current={id=105}}
step(paused)
step(stale)
assert(core:GetAccountBalance(ids[104])=='1000')
local gate=coroutine.create(function() expect(EWE.Services.run(function() coroutine.yield() end)) end)
step(gate)
local timeout=coroutine.create(function()
    local ok,err=bank.DebitAccount(ids[106],1)
    assert(not ok and err=='BUSY')
end)
step(timeout)
for _,timer in ipairs(timers) do timer() end
step(timeout)
step(gate)
assert(core:GetAccountBalance(ids[106])=='1000' and core:GetServiceMetrics().timeouts==1)
print('Joint double-spend, competing settlement, stale session and timeout checks passed')
""")
