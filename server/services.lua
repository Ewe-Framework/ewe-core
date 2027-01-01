-- Operations are exclusive unless all affected account IDs are known, or read-only.
local S = {}
EWE.Services = S
local held,queue={},{}
local first,last,active,exclusive,waiting=1,0,0,false,0
local retry={}
local stats={started=0,peak=0,maxQueue=0,timeouts=0,slow=0,maxWaitMs=0,maxRunMs=0}
local parallelism=8
function S.check(value,reason)
    if not value then error(reason or 'INVALID',0) end
    return value
end
function S.name(v)
    return type(v)=='string' and #v<=64 and v:match('^[a-z][a-z0-9_%-]*$')
end
function S.label(v,n)
    return type(v)=='string' and #v<=(n or 64) and v:find('%S') and not v:find('%c')
end
function S.id(v)
    return math.type(v)=='integer' and v>0 and v<=4294967295
end
function S.char(src)
    local s=EWE.Sessions[src]
    return s and s.state=='ready' and s.current.id
end
function S.exists(id)
    return S.id(id) and MySQL.scalar.await('SELECT id FROM ewe_characters WHERE id=? AND deleted_at IS NULL',{id})
end
function S.online(id)
    for src in pairs(EWE.Sessions) do if S.char(src)==id then return src end end
end
function S.query(sql,...)
    return {query=sql,values={...}}
end
function S.commit(queries)
    local start=GetGameTimer()
    local ok=MySQL.transaction.await(queries)
    local elapsed=GetGameTimer()-start
    stats.maxCommitMs=math.max(stats.maxCommitMs or 0,elapsed)
    if elapsed>=100 then stats.slowCommits=(stats.slowCommits or 0)+1 end
    S.check(ok,'STORAGE_ERROR')
end
-- Reserve both sides atomically. A busy account only blocks requests
-- touching it. Preserve their order and never pass an exclusive request.
local function admit()
    if exclusive or active>=parallelism then return end
    local blocked,wake={},{}
    for i=first,last do
        local ticket=queue[i]
        if ticket then
            local keys,available=ticket.keys,true
            if not keys then
                if active>0 then break end
                exclusive=true
            else
                for _,id in ipairs(keys) do
                    if held[id] or blocked[id] then available=false end
                end
                for _,id in ipairs(keys) do
                    if available then held[id]=true else blocked[id]=true end
                end
            end
            if available then
                active=active+1
                stats.peak=math.max(stats.peak,active)
                waiting=waiting-1
                queue[i]=nil
                ticket.ready=true
                if ticket.wake then wake[#wake+1]=ticket.wake end
                if exclusive or active>=parallelism then break end
            end
        end
    end
    while first<=last and not queue[first] do first=first+1 end
    if waiting==0 then first,last=1,0 end
    for _,signal in ipairs(wake) do signal:resolve(true) end
end
local function release(keys)
    if keys then for _,id in ipairs(keys) do held[id]=nil end
    else exclusive=false end
    active=active-1
    admit()
end
local function run(keys,fn,...)
    if not S.ready then return false,'NOT_READY' end
    local start=GetGameTimer()
    last=last+1
    local slot,ticket=last,{keys=keys}
    queue[slot]=ticket
    waiting=waiting+1
    admit()
    if not ticket.ready then
        stats.maxQueue=math.max(stats.maxQueue,waiting)
        -- Wake on admission, instead of polling once per waiting player.
        ticket.wake=promise.new()
        SetTimeout(8000,function()
            if queue[slot]~=ticket then return end
            queue[slot]=nil
            waiting=waiting-1
            stats.timeouts=stats.timeouts+1
            ticket.wake:resolve(false)
            admit()
        end)
        if not Citizen.Await(ticket.wake) then return false,'BUSY' end
    end
    local acquired=GetGameTimer()
    local ok,result=pcall(fn,...)
    release(keys)
    local elapsed=GetGameTimer()-acquired
    stats.started=stats.started+1
    stats.maxWaitMs=math.max(stats.maxWaitMs,acquired-start)
    stats.maxRunMs=math.max(stats.maxRunMs,elapsed)
    if elapsed>=250 then stats.slow=stats.slow+1 end
    -- A loan transfer also touches credit and possibly a reserve. Re-read
    -- and authorise everything exclusively before staging any writes.
    if not ok and result==retry and keys then return run(nil,fn,...) end
    if not ok then
        if type(result)=='string' and result:match('^[A-Z_]+$') then return false,result end
        print('EWE service error: '..tostring(result))
        return false,'FAILED'
    end
    return true,result
end
function S.requireExclusive()
    if not exclusive then error(retry,0) end
end
function S.run(fn,...) return run(nil,fn,...) end
function S.read() return {} end
function S.runRead(fn,...) return run({},fn,...) end
function S.accounts(a,b)
    if S.id(a) and (b==nil or S.id(b)) then return {a,b} end
end
function S.recordPass(name,elapsed)
    stats[name..'LastMs']=elapsed
    stats[name..'MaxMs']=math.max(stats[name..'MaxMs'] or 0,elapsed)
end
exports('GetServiceMetrics',function()
    local out={running=active,queued=waiting,parallelism=parallelism}
    for k,v in pairs(stats) do out[k]=v end
    return out
end)
function S.export(name,fn,scope)
    exports(name,function(...)
        local resource=GetInvokingResource()
        return run(scope and scope(...) or nil,fn,resource,...)
    end)
end
function S.actorExport(name,fn,scope)
    exports(name,function(src,...)
        local resource,session=GetInvokingResource(),EWE.Sessions[src]
        local actor=S.char(src)
        if src~=0 and not actor then return false,'NOT_READY' end
        return run(scope and scope(...) or nil,function(...)
            S.check(EWE.Sessions[src]==session and S.char(src)==actor,'STALE')
            return fn(resource,src,...)
        end,...)
    end)
end
exports('ServicesReady',function() return S.ready==true end)
function S.start()
    for statement in LoadResourceFile(GetCurrentResourceName(),'sql/services.sql'):gmatch('([^;]+);') do
        MySQL.query.await(statement)
    end
    EWE.Jobs.start()
    EWE.Finance.start()
    S.ready=true
end
