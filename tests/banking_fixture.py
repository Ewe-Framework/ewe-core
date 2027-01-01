"""Integration test using a disposable localhost MariaDB and simulated FiveM natives.
Run from the EWE directory. Requires lupa, pymysql and EWE_TEST_PORT.
Only use an isolated MariaDB with ewe_banking_test_db in its data directory name.
A fresh, uniquely named database is created for each run and retained for inspection.
"""
import os
from pathlib import Path
import pymysql, time,json,decimal
from lupa.lua54 import LuaRuntime,lua_type
lua=LuaRuntime(unpack_returned_tuples=True)
g=lua.globals()
db=pymysql.connect(host='127.0.0.1',port=int(os.environ['EWE_TEST_PORT']),user=os.getenv('EWE_TEST_USER','root'),password=os.getenv('EWE_TEST_PASSWORD',''),autocommit=True,cursorclass=pymysql.cursors.DictCursor)
c=db.cursor()
c.execute('SELECT @@datadir d')
if 'ewe_banking_test_db' not in c.fetchone()['d']: raise RuntimeError('Expected a disposable MariaDB instance')
name='test'+str(time.time_ns())
c.execute('CREATE DATABASE '+name)
db.select_db(name)
for statement in Path('ewe-core/sql/schema.sql').read_text(encoding='utf-8-sig').split(';'):
 if statement.strip(): c.execute(statement)
def seed_accounts(ids):
 c.executemany("INSERT INTO ewe_accounts(id,primary_identifier) VALUES(%s,%s)",[(i,'test:'+str(i)) for i in ids])
seed_accounts(range(1,4))
def seed_players(ids):
 seed_accounts(ids)
 c.executemany("INSERT INTO ewe_characters(id,account_id,slot,citizen_id,identity_data,appearance) VALUES(%s,%s,1,%s,'{}','{}')",[(i,i,f'TST{i:05d}') for i in ids])
 lua.execute('EWE.CitizenIDs.start()')
def obj(v):
 if lua_type(v)=='table':
  if len(v)>0:return [obj(v[i+1]) for i in range(len(v))]
  return {k:obj(x) for k,x in v.items()}
 return v
def table(v):
 if type(v)==decimal.Decimal:return int(v)
 if isinstance(v,(list,dict)):return lua.table_from(v,recursive=True)
 return v
def query(mode,sql,params=None):
 if mode=='transaction':
  try:
   db.begin()
   for it in obj(sql):query('update',it['query'],it['values'])
   db.commit()
   return True
  except Exception as e:
   db.rollback()
   print(e)
   return False
 args=obj(params) if params is not None else []
 try:n=c.execute(sql.replace('%','%%').replace('?','%s'),tuple(args))
 except:
  print(sql,args)
  raise
 if mode=='insert':return c.lastrowid
 if mode=='update':return n
 rows=[{k:table(v) for k,v in x.items()} for x in c.fetchall()]
 if mode=='scalar':return next(iter(rows[0].values())) if rows else None
 if mode=='single':return table(rows[0]) if rows else None
 return table(rows)
g.query=query
g.encode=lambda t:json.dumps(obj(t))
g.decode=lambda s:table(json.loads(s))
g.LoadResourceFile=lambda res,path:Path(res,path).read_text(encoding='utf8')
def load(path):lua.execute(Path(path).read_text(encoding='utf8'))
lua.execute("""
MySQL={} json={encode=encode,decode=decode}
for _,m in ipairs({'query','update','scalar','single','transaction','insert'}) do
 MySQL[m]={await=function(...) return query(m,...) end}
end
EWE={Sessions={},RefreshCommands=function() end} Config={} resource='ewe-core' invoking='ewe-banking'
for i=1,3 do EWE.Sessions[i]={state='ready',current={id=i}} end
function GetCurrentResourceName() return resource end
function GetInvokingResource() return invoking end
function GetResourceState() return 'started' end
function GetGameTimer() return 0 end
function vector3(...) return {...} end
vector4=vector3
function SetTimeout(ms,fn) fn() end
function Wait() end
function GetPlayers() return {} end
function TriggerEvent() end
function RegisterCommand() end
handlers={} function AddEventHandler(k,f) handlers[k]=f end
function TriggerClientEvent(...) response={...} end
function GetPlayerRoutingBucket() return 0 end
function GetPlayerPed(s) return s end
function GetEntityCoords() return {} end
function NearestBankLocation() return Config.Locations[1] end
events={} threads={} core={} bank={}
function RegisterNetEvent(name,f) events[name]=f end
function CreateThread(f) threads[#threads+1]=f end
exports=setmetatable({['ewe-core']=core},{__call=function(_,name,f)
 if resource=='ewe-core' then bank[name]=f core[name]=function(_,...)
  local prev=invoking
  -- The core proxy represents calls from banking even during core-only tests.
  invoking=resource=='ewe-businesses' and resource or 'ewe-banking'
  local t=table.pack(f(...))
  invoking=prev
  return table.unpack(t,1,t.n)
 end else bank[name]=f end
end})
function core:GetCharacter(src) return EWE.Sessions[src].current end
function expect(ok,res) assert(ok,tostring(res)) return res end
""")
for path in ['config/main','config/jobs','server/citizen_ids','server/services','server/jobs','server/bank_numbers','server/finances','server/bank_services','server/bank_credit','server/bank_loan_accounts','server/bank_loans','server/bank_reports','server/bank_interest']:load('ewe-core/'+path+'.lua')
lua.execute("""
EWE.CitizenIDs.start()
for i=1,3 do
    assert(EWE.CitizenIDs.create(i,1,{first='Pat',last='Smith'},{})==i)
    EWE.Sessions[i].current.citizenId=core:GetCitizenIDByCharacterID(i)
end
EWE.Services.start()
resource='ewe-banking'
""")
for path in ['config','server/main']:load('ewe-banking/'+path+'.lua')
lua.execute("""
threads[#threads]()
Bank=EWE.Bank
assert(core:BankingReady() and core:GetDefaultCurrency()=='NZD')
assert(expect(core:EnsureDefaultAccount(1))==1)
""")
