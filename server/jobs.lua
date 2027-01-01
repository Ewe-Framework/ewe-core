local S,C=EWE.Services,Config.Employment
local check,q=S.check,S.query
local J={jobs={},employees={}}
EWE.Jobs=J
local jobs,staff,types,active=J.jobs,J.employees,{},{}
local standard={}
for _,key in ipairs({'Hire','Fire','Promote','Demote','ManageRoles','ManagePermissions',
    'ManageSalaries','ManageFunds','ViewEmployees','ManageDuty','ViewLogs'}) do standard[key]=true end

local function equal(a,b)
    if type(a)~='table' or type(b)~='table' then return a==b end
    for key,value in pairs(a) do if not equal(value,b[key]) then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
local function copy(value) return json.decode(json.encode(value)) end
local function enabled(name)
    local j=jobs[name]
    return j and not j.Archived and active[name] and GetResourceState(j.Provider)=='started'
end
local function employee(id,name)
    local e=staff[name] and staff[name][id]
    if e and enabled(name) and not e.Suspended and jobs[name].Roles[e.Role] then return e end
end
function J.has(id,name,key,duty)
    local e=employee(id,name)
    if not e then return false end
    local j=jobs[name]
    local rule=j.Permissions[key]
    if (duty or (rule and rule.RequireDuty)) and not e.OnDuty then return false end
    if not key then return true end
    if not rule and not standard[key] then return false end
    if e.Overrides[key]~=nil then return e.Overrides[key]==true end
    return j.Roles[e.Role].Permissions[key]==true
end
function J.command(src,rule)
    return J.has(S.char(src),rule.Name,rule.Permission,rule.RequireDuty)
end
local function notify(action,name,id,actor)
    SetTimeout(0,function()
        for src in pairs(EWE.Sessions) do
            if not id or S.char(src)==id then EWE.RefreshCommands(src) end
        end
        TriggerEvent('ewe:jobs:'..action,{job=name,characterId=id,actor=actor})
        TriggerEvent('ewe:jobs:changed',name,id)
    end)
end
local function audit(name,actor,id,action,data)
    return q('INSERT INTO ewe_employment_logs(job,actor,employee,action_name,details) VALUES(?,?,?,?,?)',
        name,actor or 0,id or 0,action,json.encode(data or {}))
end
function J.start()
    for _,row in ipairs(MySQL.query.await('SELECT * FROM ewe_job_types')) do types[row.name]=row end
    for _,row in ipairs(MySQL.query.await('SELECT * FROM ewe_jobs')) do
        jobs[row.name]=json.decode(row.definition)
        staff[row.name]= {}
    end
    for _,r in ipairs(MySQL.query.await([[SELECT e.* FROM ewe_employees e JOIN ewe_characters c
        ON c.id=e.character_id WHERE c.deleted_at IS NULL]])) do
        staff[r.job]=staff[r.job] or {}
        staff[r.job][r.character_id]={CharacterId=r.character_id,Role=r.role_name,Primary=r.is_primary==1,
            Suspended=r.suspended==1,Overrides=json.decode(r.overrides_json),OnDuty=false}
    end
    MySQL.update.await('UPDATE ewe_duty_logs SET ended_at=NOW() WHERE ended_at IS NULL')
end
local function provider(resource,kind)
    check(C.Providers[resource] and C.Providers[resource][kind],'DENIED')
end
S.export('RegisterJobType',function(resource,name,data)
    provider(resource,name)
    check(S.name(name) and (not types[name] or types[name].provider==resource),'CONFLICT')
    MySQL.query.await([[INSERT INTO ewe_job_types(name,provider,definition) VALUES(?,?,?)
        ON DUPLICATE KEY UPDATE definition=VALUES(definition)]],{name,resource,json.encode(data or {})})
    types[name]={provider=resource}
end)
local function validate(j)
    check(S.name(j.Name) and S.name(j.Type) and S.label(j.Title) and next(j.Roles))
    provider(j.Provider,j.Type)
    for k,v in pairs(j.Permissions) do
        check(S.label(k) and type(v)=='table' and S.label(v.Title))
    end
    for name,role in pairs(j.Roles) do
        check(S.name(name) and S.label(role.Title) and S.id(role.Rank))
        role.Permissions=role.Permissions or {}
        for key,v in pairs(role.Permissions) do check(S.label(key) and type(v)=='boolean') end
        local pay=role.Salary
        if pay and pay.Enabled then
            check(S.id(pay.Interval) and pay.Interval<=525600 and S.label(pay.Currency,16))
            check(S.id(pay.Amount) or (type(pay.Amount)=='string' and pay.Amount:match('^[1-9]%d*$') and #pay.Amount<=60))
            check(pay.PaymentSource=='system' or pay.PaymentSource=='business' or pay.PaymentSource=='government' or pay.PaymentSource=='custom')
        end
    end
end
local function save(j,action,actor,extra)
    validate(j)
    local name=j.Name
    local queries={
        q([[INSERT INTO ewe_jobs(name,provider,definition) VALUES(?,?,?)
            ON DUPLICATE KEY UPDATE definition=VALUES(definition)]],name,j.Provider,json.encode(j)),
        audit(name,actor,nil,action,j)}
    for _,statement in ipairs(extra or {}) do queries[#queries+1]=statement end
    S.commit(queries)
    jobs[name]=j
    staff[name]=staff[name] or {}
    if j.Archived then active[name]=nil end
    notify(action,name,nil,actor)
    return name
end
local function register(resource,name,data)
    local prev=jobs[name]
    check(not prev or (prev.Provider==resource and not prev.Dynamic),'CONFLICT')
    local j=copy(data)
    j.Name,j.Provider,j.Dynamic,j.Permissions=name,resource,false,j.Permissions or {}
    validate(j)
    if not equal(prev,j) then save(j,'registered') end
    if EWE.Finance.default then EWE.Finance.provision(j) end
    active[name]=true
    notify('available',name)
    return name
end
S.export('RegisterJob',register)
S.export('RegisterJobs',function(resource,definitions)
    for name,data in pairs(definitions) do register(resource,name,data) end
end)
S.export('ActivateJobs',function(resource)
    for name,j in pairs(jobs) do
        if j.Dynamic and j.Provider==resource and not j.Archived then
            provider(resource,j.Type)
            active[name]=true
            notify('available',name)
        end
    end
end)
S.export('CreateJob',function(resource,data,founder,role)
    local j=copy(data)
    check(not jobs[j.Name] and not staff[j.Name],'CONFLICT')
    j.Dynamic,j.Provider,j.Permissions=true,resource,j.Permissions or {}
    local extra={}
    local primary=true
    if founder then
        local count=0
        for _,rows in pairs(staff) do if rows[founder] then count=count+1 end end
        check(count<C.MaxJobs,'JOB_LIMIT')
        primary=count==0
        check(S.exists(founder) and j.Roles[role])
        extra[1]=q("INSERT INTO ewe_employees(job,character_id,role_name,overrides_json,is_primary) VALUES(?,?,?,'{}',?)",j.Name,founder,role,primary)
    end
    if j.BusinessAccounts then EWE.Finance.business(j,extra) end
    save(j,'created',founder,extra)
    if founder then staff[j.Name][founder]={CharacterId=founder,Role=role,Overrides={},OnDuty=false,Primary=primary} end
    active[j.Name]=true
    return j.Name
end)
local function owned(resource,name)
    local j=jobs[name]
    check(j and j.Provider==resource and not j.Archived,'DENIED')
    return copy(j)
end
S.export('RegisterJobPermissions',function(resource,name,permissions)
    local j=owned(resource,name)
    for k,v in pairs(permissions) do j.Permissions[k]=v end
    return save(j,'permissionsChanged')
end)
S.export('UpdateJob',function(resource,name,patch)
    local j=owned(resource,name)
    check(j.Dynamic)
    for _,key in ipairs({'Title','ShortTitle','Colour','Duty','PayrollAccount','Accounts'}) do
        if patch[key]~=nil then j[key]=patch[key] end
    end
    return save(j,'updated')
end)
S.export('ArchiveJob',function(resource,name)
    local j=owned(resource,name)
    check(j.Dynamic and not next(staff[name]),'HAS_EMPLOYEES')
    j.Archived=true
    return save(j,'archived')
end)
local function inRange(j,id,rank,key)
    local e=employee(id,j.Name)
    local h=j.HierarchyPermissions or {}
    return e and (j.Roles[e.Role].Rank<rank or h[key]==true or (h[key]==nil and C.HierarchyPermissions[key]==true))
end
local function canAssign(id,j,role,key)
    local r=j and j.Roles[role]
    if not r or r.Protected or not J.has(id,j.Name,key) or not inRange(j,id,r.Rank,key) then return false end
    for k,v in pairs(r.Permissions) do
        if v and not J.has(id,j.Name,k) then return false end
    end
    return true
end
local function canManage(id,target,name,key)
    local j,e=jobs[name],staff[name] and staff[name][target]
    local role=e and j and j.Roles[e.Role]
    return id~=target and role and not role.Protected and J.has(id,name,key) and inRange(j,id,role.Rank,key) or false
end
S.actorExport('SetJobSalary',function(resource,src,name,key,value,interval)
    local actor=check(S.char(src))
    local j=copy(check(jobs[name]))
    local role=check(j.Roles[key])
    check(j.Dynamic and not role.Protected and J.has(actor,name,'ManageSalaries')
        and inRange(j,actor,role.Rank,'ManageSalaries') and staff[name][actor].Role~=key,'DENIED')
    if value==false then role.Salary=nil
    else
        role.Salary={Enabled=true,PaymentSource='business',Currency=check(EWE.Finance.default,'BANKING_NOT_READY'),
            Amount=value,Interval=interval,RequireDuty=true}
    end
    return save(j,'salaryChanged',actor)
end)
local function changeRole(action)
    return function(resource,src,name,key,def)
        local j=copy(check(jobs[name]))
        local actor=check(S.char(src),'NOT_READY')
        check(j.Dynamic and J.has(actor,name,'ManageRoles'),'DENIED')
        local old=j.Roles[key]
        check((action=='create')==(old==nil),'CONFLICT')
        if old then
            check(not old.Protected and inRange(j,actor,old.Rank,'ManageRoles') and staff[name][actor].Role~=key,'DENIED')
        end
        if action=='delete' then
            for _,e in pairs(staff[name]) do check(e.Role~=key,'ROLE_IN_USE') end
            j.Roles[key]=nil
        else
            check(not def.Protected and not def.Salary,'DENIED')
            if old then
                for k,allowed in pairs(old.Permissions) do
                    if allowed then check(J.has(actor,name,k),'DENIED') end
                end
            end
            def.Salary=old and old.Salary
            def.Permissions=def.Permissions or {}
            j.Roles[key]=def
            check(canAssign(actor,j,key,'ManageRoles') and J.has(actor,name,'ManagePermissions'),'DENIED')
            check(inRange(j,actor,def.Rank,'ManagePermissions') and
                (not old or inRange(j,actor,old.Rank,'ManagePermissions')),'DENIED')
        end
        return save(j,'permissionsChanged',actor)
    end
end
S.actorExport('CreateJobRole',changeRole('create'))
S.actorExport('UpdateJobRole',changeRole('update'))
S.actorExport('DeleteJobRole',changeRole('delete'))
local function memberships(id)
    local list={}
    for name,rows in pairs(staff) do
        local e=rows[id]
        if e then
            local entry=copy(e)
            entry.Active=enabled(name) and true or false
            entry.Title=jobs[name] and jobs[name].Title or name
            list[name]=entry
        end
    end
    return list
end
local function count(id)
    local n=0
    for _,rows in pairs(staff) do if rows[id] then n=n+1 end end
    return n
end
local function hire(resource,src,target,name,role)
    local actor=S.char(src)
    local j=jobs[name]
    check(enabled(name) and j.Roles[role] and S.id(target),'UNKNOWN_ROLE')
    if src==0 then check(resource==j.Provider or (resource=='ewe-core' and not j.Dynamic),'DENIED')
    else check(actor~=target and canAssign(actor,j,role,'Hire'),'DENIED') end
    check(not staff[name][target] and count(target)<C.MaxJobs,'JOB_LIMIT')
    check(S.exists(target),'NO_CHARACTER')
    local primary=count(target)==0
    S.commit({q("INSERT INTO ewe_employees(job,character_id,role_name,overrides_json,is_primary) VALUES(?,?,?,'{}',?)",name,target,role,primary),
        audit(name,actor,target,'hired',{role=role})})
    staff[name][target]={CharacterId=target,Role=role,Primary=primary,Overrides={},OnDuty=false}
    notify('hired',name,target,actor)
end
S.actorExport('HireEmployee',hire)
-- Console-only provisioning for the first employee of a configured job.
RegisterCommand('ewe_hire',function(src,args)
    if src~=0 then return end
    local ok,result=S.run(hire,'ewe-core',0,tonumber(args[1]),args[2],args[3])
    print(ok and 'Employee hired' or ('Could not hire employee: '..tostring(result)))
end,true)
local function endShift(name,id)
    return q('UPDATE ewe_duty_logs SET ended_at=NOW() WHERE job=? AND character_id=? AND ended_at IS NULL',name,id)
end
S.actorExport('FireEmployee',function(resource,src,target,name,reason)
    local actor=check(S.char(src))
    local e=check(staff[name] and staff[name][target])
    local j=check(jobs[name])
    check(canManage(actor,target,name,'Fire') or (actor==target and C.AllowSelfResignation
        and j.Roles[e.Role] and not j.Roles[e.Role].Protected),'DENIED')
    local queries={q('DELETE FROM ewe_employees WHERE job=? AND character_id=?',name,target),
        endShift(name,target),audit(name,actor,target,'fired',{reason=reason})}
    local nextPrimary
    if e.Primary then
        for k,rows in pairs(staff) do
            if k~=name and rows[target] then
                nextPrimary=rows[target]
                queries[#queries+1]=q('UPDATE ewe_employees SET is_primary=1 WHERE job=? AND character_id=?',k,target)
                break
            end
        end
    end
    S.commit(queries)
    staff[name][target]=nil
    if nextPrimary then nextPrimary.Primary=true end
    notify('fired',name,target,actor)
end)
S.actorExport('SetEmployeeRole',function(resource,src,target,name,role)
    local j,e=check(jobs[name]),check(staff[name] and staff[name][target])
    local actor=check(S.char(src))
    local key=check(j.Roles[role]).Rank<check(j.Roles[e.Role]).Rank and 'Promote' or 'Demote'
    check(canManage(actor,target,name,key) and canAssign(actor,j,role,key),'DENIED')
    S.commit({q('UPDATE ewe_employees SET role_name=? WHERE character_id=? AND job=?',role,target,name),
        audit(name,actor,target,'roleChanged',{from=e.Role,to=role})})
    e.Role=role
    notify('roleChanged',name,target,actor)
end)
S.actorExport('SetEmployeePermissions',function(resource,src,target,name,patch)
    local actor=check(S.char(src))
    check(canManage(actor,target,name,'ManagePermissions'),'DENIED')
    local e=staff[name][target]
    local overrides=copy(e.Overrides)
    for k,v in pairs(patch) do
        check(J.has(actor,name,k),'DENIED')
        if v=='inherit' then overrides[k]=nil else check(type(v)=='boolean') overrides[k]=v end
    end
    S.commit({q('UPDATE ewe_employees SET overrides_json=? WHERE job=? AND character_id=?',json.encode(overrides),name,target),
        audit(name,actor,target,'permissionsChanged',patch)})
    e.Overrides=overrides
    notify('permissionsChanged',name,target,actor)
end)
S.actorExport('SuspendEmployee',function(resource,src,target,name,value)
    local actor=check(S.char(src))
    check(canManage(actor,target,name,'ManageDuty') and type(value)=='boolean','DENIED')
    S.commit({q('UPDATE ewe_employees SET suspended=? WHERE job=? AND character_id=?',value,name,target),
        endShift(name,target),audit(name,actor,target,'suspended',{value=value})})
    local e=staff[name][target]
    e.Suspended,e.OnDuty=value,false
    notify('suspended',name,target,actor)
end)
S.actorExport('SetPrimaryJob',function(resource,src,name)
    local id=check(S.char(src))
    check(employee(id,name),'DENIED')
    MySQL.update.await('UPDATE ewe_employees SET is_primary=(job=?) WHERE character_id=?',{name,id})
    for k,rows in pairs(staff) do if rows[id] then rows[id].Primary=k==name end end
    notify('primaryChanged',name,id,id)
end)
local function duty(id,name,value,actor)
    local e=check(staff[name] and staff[name][id],'NO_JOB')
    if value==e.OnDuty then return end
    if value then
        local j=check(jobs[name])
        check(employee(id,name) and (not j.Duty or j.Duty.Enabled~=false) and S.online(id),'DENIED')
        if not C.AllowMultipleDuty then
            for _,rows in pairs(staff) do check(not rows[id] or not rows[id].OnDuty,'ALREADY_ON_DUTY') end
        end
    end
    S.commit({value and q('INSERT INTO ewe_duty_logs(job,character_id) VALUES(?,?)',name,id) or endShift(name,id),
        audit(name,actor,id,'dutyChanged',{enabled=value})})
    e.OnDuty=value
    notify('dutyChanged',name,id,actor)
end
S.actorExport('SetDuty',function(resource,src,name,value,target)
    local id=check(S.char(src))
    check(type(value)=='boolean' and (not target or target==id or canManage(id,target,name,'ManageDuty')),'DENIED')
    duty(target or id,name,value,id)
end)
local function players(name,kind)
    local result={}
    for src in pairs(EWE.Sessions) do
        for key,j in pairs(jobs) do
            if (key==name or j.Type==kind) and J.has(S.char(src),key,nil,true) then
                result[#result+1]=src
                break
            end
        end
    end
    return result
end
exports('GetJobTypes',function()
    local definitions={}
    for k,v in pairs(types) do definitions[k]=json.decode(v.definition) end
    return definitions
end)
exports('GetRegisteredJobs',function() return jobs end)
exports('GetJobDefinition',function(name) return jobs[name] end)
exports('JobExists',function(name) return enabled(name)==true end)
exports('GetEmployees',function(name) return staff[name] or {} end)
exports('GetEmployee',function(name,id) return staff[name] and staff[name][id] end)
exports('GetCharacterJobs',memberships)
exports('GetPlayerJobs',function(src) return memberships(S.char(src)) end)
exports('GetPrimaryJob',function(src)
    for name,e in pairs(memberships(S.char(src))) do if e.Primary then return name,e end end
    return nil,C.UnemployedTitle
end)
exports('HasJob',function(src,name) return J.has(S.char(src),name) end)
exports('HasJobType',function(src,kind)
    for name,j in pairs(jobs) do if j.Type==kind and employee(S.char(src),name) then return true end end
    return false
end)
exports('GetJobRoles',function(name) return jobs[name] and jobs[name].Roles end)
exports('GetJobRole',function(src,name) local e=employee(S.char(src),name) return e and e.Role end)
exports('GetJobRank',function(src,name) local e=employee(S.char(src),name) return e and jobs[name].Roles[e.Role].Rank end)
exports('HasJobPermission',function(src,name,key) return type(key)=='string' and J.has(S.char(src),name,key) end)
exports('GetJobPermissions',function(src,name)
    local result={}
    for _,keys in ipairs({standard,jobs[name] and jobs[name].Permissions or {}}) do
        for k in pairs(keys) do result[k]=J.has(S.char(src),name,k) end
    end
    return result
end)
exports('CanManageEmployee',function(src,target,name,key) return canManage(S.char(src),target,name,key or 'Fire') end)
exports('CanAssignJobRole',function(src,name,role,key) return canAssign(S.char(src),jobs[name],role,key or 'Hire') end)
exports('IsOnDuty',function(src,name) return J.has(S.char(src),name,nil,true) end)
exports('GetDutyPlayers',function(name) return players(name) end)
exports('GetDutyCount',function(name) return #players(name) end)
exports('GetDutyPlayersByType',function(kind) return players(nil,kind) end)
exports('GetDutyCountByType',function(kind) return #players(nil,kind) end)

AddEventHandler('ewe:player:ready',function(src,id)
    for name,j in pairs(jobs) do
        if j.Duty and j.Duty.Default and employee(id,name) then S.run(duty,id,name,true,id) end
    end
end)
AddEventHandler('ewe:player:leaving',function(src,id)
    if not id or not C.ResetDutyOnDisconnect then return end
    CreateThread(function()
        for name,rows in pairs(staff) do
            if rows[id] and rows[id].OnDuty then S.run(duty,id,name,false,id) end
        end
    end)
end)
AddEventHandler('onResourceStop',function(resource)
    for name,j in pairs(jobs) do
        if j.Provider==resource then
            active[name]=nil
            notify('unavailable',name)
            CreateThread(function()
                for id,e in pairs(staff[name]) do if e.OnDuty then S.run(duty,id,name,false) end end
            end)
        end
    end
end)
