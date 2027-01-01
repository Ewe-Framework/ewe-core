"""Sequential workload on the disposable MariaDB fixture in banking_fixture.py.
Run from [ewe] with python -B ewe-core/tests/banking_load.py and EWE_TEST_PORT.
Measures Lua + local SQL, excluding FiveM ticks, networking and request pacing.
"""
from time import perf_counter
from statistics import median, quantiles
from banking_fixture import seed_players, lua, g, c

players = range(101, 221)
seed_players(players)
lua.execute("""
exports['ewe-inventory']={ItemExists=function() return true end}
local start=os.time()
local clock=0
function GetGameTimer() clock=clock+250 return clock end
os.time=function() return start end
local accounts={}
for i=101,220 do
    EWE.Sessions[i]={state='ready',current={id=i,citizenId=core:GetCitizenIDByCharacterID(i)}}
    source=i
    local id=expect(core:EnsureDefaultAccount(i))
    accounts[i]=id
    local t=expect(bank.GetLoanQuote({CharacterId=i,Product='personal',Principal=100000,TermDays=30}))
    events['ewe:banking:acceptQuote'](t.Id)
    expect(bank.CreateLoan({QuoteId=t.Id,RepaymentAccount=id,Reference='load-'..i}))
end
local function ask(d)
    d.request=GetGameTimer()
    response=nil
    events['ewe:bank:request'](d)
    assert(response and response[4],response and tostring(response[5]) or 'Missing response')
    return response[5]
end
function workload(i,action)
    source=i
    if action=='open' then
        assert(#ask({action='open'}).accounts==2)
        ask({action='statement',id=accounts[i],page=0})
    elseif action=='credit' then
        assert(ask({action='credit'}).active==1)
    elseif action=='timeline' then
        ask({action='timeline',Days=30})
    elseif action=='transfer' then
        expect(core:BankPayment(i,'Transfer',accounts[i],accounts[i==220 and 101 or i+1],100,'load-transfer-'..i))
    else
        local days={idle=0,daily=1,due=7,catchup=14}
        os.time=function() return start+(days[action] or i)*86400 end
        EWE.Bank.processInterest()
        EWE.Bank.processLoans()
    end
end
""")

calls = 0
execute = c.execute
def counted(*args, **kwargs):
    global calls
    calls += 1
    return execute(*args, **kwargs)
c.execute = counted

g.workload(101,'idle')  # Warm the scheduler queries.
for action in ['idle', 'open', 'credit', 'timeline', 'transfer', 'daily', 'due', 'catchup']:
    if action=='due':
        for day in range(2,7):
            g.workload(day,'advance')
    calls = 0
    times = []
    for player in ([101] if action in ('idle','daily','due','catchup') else players):
        start = perf_counter()
        g.workload(player, action)
        times.append(1000*(perf_counter()-start))
    result = f'{action:10} count={len(times)} SQL={calls} total={sum(times):.1f}ms'
    if len(times)>1:
        result += f' median={median(times):.2f}ms p95={quantiles(times,n=100)[94]:.2f}ms'
    print(result)
c.execute = execute
c.execute("""SELECT COUNT(*) AS n FROM ewe_bank_loans WHERE reference_key LIKE 'load-%' AND outstanding<principal""")
assert c.fetchone()['n']==len(players)
c.execute('SELECT COUNT(*) AS n FROM ewe_bank_loan_payments')
assert c.fetchone()['n']==2*len(players)
c.execute('SELECT COUNT(*) AS n FROM ewe_loan_interest')
assert c.fetchone()['n']==14*len(players)
