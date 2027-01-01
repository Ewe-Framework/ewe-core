"""Run from [ewe] with EWE_TEST_PORT set to the disposable MariaDB fixture."""
from banking_fixture import lua, load, seed_accounts
seed_accounts(range(53,59))

lua.execute("""
local first=core:GetCitizenID(1)
assert(first:match('^[A-HJ-NP-Z][A-HJ-NP-Z][A-HJ-NP-Z]%d%d%d%d%d$'))
assert(first~=core:GetCitizenID(2) and not core:GetCitizenID(99))
assert(first==core:GetCitizenIDByCharacterID(1))
assert(core:GetCharacterByCitizenID(' '..first:lower()..' ').id==1)
assert(not core:GetCharacterByCitizenID(1))
assert(not core:GetCharacterByCitizenID('1'))
local C=EWE.CitizenIDs
Config.CitizenID.Format='NZ-AAA####'
C.start()
local id=C.create(53,1,{first='Pat',last='Citizen'},{})
local second=core:GetCitizenIDByCharacterID(id)
assert(second:match('^NZ%-%u%u%u%d%d%d%d$'))
assert(core:GetCharacterByCitizenID(second).identity.last=='Citizen')
assert(core:GetCitizenIDByCharacterID(1)==first)
Config.CitizenID={Format='EKI#####',Letters='I',Numbers='3'}
C.start()
local deleted=C.create(54,1,{first='Deleted',last='Tester'},{})
assert(core:GetCitizenIDByCharacterID(deleted)=='EKI33333')
MySQL.update.await('UPDATE ewe_characters SET deleted_at=NOW() WHERE id=?',{deleted})
C.start()
assert(not core:GetCharacterByCitizenID('eki33333'))
assert(not pcall(C.create,55,1,{},{}))
Config.CitizenID={Format='AA-#',Letters='B',Numbers='01'}
C.start()
local a=C.create(56,1,{},{})
local b=C.create(57,1,{},{})
assert(core:GetCitizenIDByCharacterID(a)~=core:GetCitizenIDByCharacterID(b))
assert(not pcall(C.create,58,1,{},{}))
assert(core:GetCitizenIDByCharacterID(1)==first and core:GetCitizenIDByCharacterID(id)==second)
print('Citizen ID assignment, offline lookup, deletion, mask changes and collision handling passed')

local ticks=0
function GetGameTimer() ticks=ticks+250 return ticks end
local function branch(src,d)
    source=src
    d.request=GetGameTimer()
    response=nil
    events['ewe:bank:request'](d)
    return response[4],response[5]
end
local joint=expect(core:OpenBankAccount(1,'joint','Family','NZD'))
local other=core:GetCitizenID(2)
assert(not branch(1,{action='share',id=joint,target=2}))
expect(branch(1,{action='share',id=joint,target=other:lower()}))
local outgoing=expect(branch(1,{action='open'}))
assert(outgoing.citizenId==first and outgoing.outgoing[1].citizenId==other)
assert(expect(branch(2,{action='open'})).invites[1].inviter==first)
expect(branch(1,{action='cancelInvite',id=joint,target=other}))
expect(branch(1,{action='share',id=joint,target=other}))
expect(branch(2,{action='invite',id=joint,accept=true}))
assert(core:HasAccountPermission(joint,2,'ViewBalance'))
local members=expect(branch(1,{action='members',id=joint}))
assert(members[1].citizenId==other and not members[1].character_id)
expect(branch(1,{action='remove',id=joint,target=other}))
assert(not core:HasAccountPermission(joint,2,'ViewBalance'))
expect(core:CreditAccount(joint,40,{Actor=1}))
local receipt=expect(branch(1,{action='statement',id=joint,page=0}))[1]
assert(receipt.actorName=='Pat Smith' and receipt.actor==nil)
print('Banking invitations, permissions, cancellation and receipt names passed')
resource='ewe-businesses'
""")
load('ewe-businesses/config.lua')
load('ewe-businesses/server.lua')
lua.execute("""
threads[#threads]()
Config.Creators['test']=true
invoking='test'
expect(bank.CreateBusiness('test_store','Test store',1))
source=1
local function employment(d)
    response=nil
    events['ewe:business:request'](d)
    assert(response[4],tostring(response[5]))
    return response[5]
end
employment({action='hire',name='test_store',target=core:GetCitizenID(2):lower(),role='employee'})
local result=employment({action='open'})
assert(result.citizenId==core:GetCitizenID(1))
local staff=result.jobs.test_store.employees
assert(#staff==2 and staff[1].citizenId and staff[2].citizenId)
employment({action='fire',name='test_store',target=core:GetCitizenID(2)})
print('Hiring, employee roster and dismissal by Citizen ID passed')
""")
