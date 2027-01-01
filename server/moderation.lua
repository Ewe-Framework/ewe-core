local active = 'revoked_at IS NULL AND (expires_at IS NULL OR expires_at > UTC_TIMESTAMP())'

local function text(value)
    if type(value) ~= 'string' or #value > 255 or value:find('%c') then return end
    return value:match('^%s*(%S.-)%s*$')
end

function EWE.BanMessage(identifier)
    local row = MySQL.single.await([[
        SELECT b.id,b.reason,DATE_FORMAT(b.expires_at,'%Y-%m-%d %H:%i UTC') AS expiry
        FROM ewe_bans b JOIN ewe_accounts a ON a.id=b.account_id
        WHERE a.primary_identifier=? AND ]]..active..' ORDER BY b.id DESC LIMIT 1',{identifier})
    if row then return ('Ban #%s (%s) - %s'):format(row.id,row.expiry or 'permanent',row.reason) end
end

AddEventHandler('playerConnecting',function(_,_,deferrals)
    local src = source
    deferrals.defer()
    Wait(0)
    local id = GetPlayerIdentifierByType(src,Config.Identifier)
    if not id then return deferrals.done('Required account identifier missing.') end
    local timeout = GetGameTimer()+15000
    while not EWE.StorageReady and GetGameTimer()<timeout do Wait(100) end
    if not EWE.StorageReady then return deferrals.done('Account storage unavailable. Please reconnect.') end
    if IsPlayerAceAllowed(src,Config.OwnerAce) then return deferrals.done() end
    local ok,message = pcall(EWE.BanMessage,id)
    if not ok then return deferrals.done('Unable to check account. Please reconnect.') end
    deferrals.done(message)
end)

exports('LogAdminAction',function(actor,action,target,details)
    MySQL.insert('INSERT INTO ewe_admin_logs (actor_id,action,target_id,details) VALUES (?,?,NULLIF(?,0),?)',
        {actor,action,target or 0,json.encode(details or {})})
end)

local function participants(actor,target,key)
    local a,t = EWE.Sessions[actor],EWE.Sessions[target]
    if not a or not t or not a.account or not t.account then return end
    if not EWE.CanManagePlayer(actor,target,key) then return end
    return a,t
end

exports('KickPlayer',function(actor,target,reason)
    local a = participants(actor,target,'KickPlayer')
    reason = text(reason)
    if not a or not reason then return false end
    DropPlayer(target,'Kicked - '..reason)
    return true
end)

exports('WarnPlayer',function(actor,target,reason)
    local a,t = participants(actor,target,'WarnPlayer')
    reason = text(reason)
    if not a or not reason then return false end
    local id = MySQL.insert.await('INSERT INTO ewe_warnings (issued_by,account_id,reason) VALUES (?,?,?)',
        {a.account,t.account,reason})
    if id and EWE.Sessions[target] == t then TriggerClientEvent('ewe:notice',target,'warning',reason) end
    return id
end)

exports('BanPlayer',function(actor,target,reason,minutes)
    local a,t = participants(actor,target,'BanPlayer')
    reason = text(reason)
    if not a or not reason or IsPlayerAceAllowed(target,Config.OwnerAce) then return false end
    if type(minutes) ~= 'number' or not math.tointeger(minutes) or minutes<0 or minutes>5256000 then return false end
    local id = MySQL.insert.await([[
        INSERT INTO ewe_bans (account_id,issued_by,reason,expires_at)
        VALUES (?,?,?,IF(?=0,NULL,DATE_ADD(UTC_TIMESTAMP(),INTERVAL ? MINUTE)))
    ]],{t.account,a.account,reason,minutes,minutes})
    if id and EWE.Sessions[target] == t and not IsPlayerAceAllowed(target,Config.OwnerAce) then
        DropPlayer(target,('Ban #%s (%s) - %s'):format(id,minutes==0 and 'permanent' or minutes..' min',reason))
    end
    return id
end)

exports('UnbanPlayer',function(actor,id,reason)
    local s = EWE.Sessions[actor]
    reason = text(reason)
    if not s or not reason or type(id) ~= 'number' or not math.tointeger(id) then return false end
    return MySQL.update.await('UPDATE ewe_bans SET revoked_at=UTC_TIMESTAMP(),revoked_by=?,revoke_reason=? WHERE id=? AND '..active,
        {s.account,reason,id}) == 1
end)

local function history(sql,account,n)
    local offset=type(n)=='number' and math.tointeger(n) and n>=0 and n<1000000 and n*25 or 0
    local rows=MySQL.query.await(sql..' ORDER BY id DESC LIMIT 26 OFFSET '..offset,account and {account} or {})
    local more=#rows>25
    if more then table.remove(rows) end
    for _,row in ipairs(rows) do
        row.issued=os.date('!%d %b %Y, %H:%M UTC',row.issued)
    end
    return rows,more
end

exports('GetPlayerWarnings',function(account,n)
    return history([[
        SELECT id,account_id,issued_by,reason,UNIX_TIMESTAMP(issued_at) AS issued
        FROM ewe_warnings WHERE account_id=?]],account,n)
end)

exports('GetPlayerKicks',function(account,n)
    return history([[
        SELECT id,target_id AS account_id,actor_id AS issued_by,UNIX_TIMESTAMP(created_at) AS issued,
            JSON_UNQUOTE(JSON_EXTRACT(details,'$.reason')) AS reason
        FROM ewe_admin_logs WHERE target_id=? AND action='kick']],account,n)
end)

exports('GetPlayerBans',function(account,n)
    local where = account and 'account_id=?' or active
    return history([[
        SELECT id,account_id,issued_by,reason,UNIX_TIMESTAMP(issued_at) AS issued,
            DATE_FORMAT(expires_at,'%d %b %Y, %H:%i UTC') AS expiry,revoked_by,revoke_reason,
            DATE_FORMAT(revoked_at,'%d %b %Y, %H:%i UTC') AS revoked_at,
            CASE WHEN revoked_at IS NOT NULL THEN 'REVOKED'
                 WHEN expires_at<=UTC_TIMESTAMP() THEN 'EXPIRED' ELSE 'ACTIVE' END AS status
        FROM ewe_bans WHERE ]]..where,account,n)
end)

local announcementTypes={info=true,success=true,warning=true,error=true}
exports('Announce',function(message,duration,level,icon,title,styles)
    -- Allow LF only in announcements. Keep moderation reasons single-line.
    if type(message)~='string' or #message>255 or not message:find('%S')
        or message:find('[%z\1-\9\11-\31\127]') then return false end
    local length=utf8.len(message)
    if not length then return false end
    -- One hex digit per Unicode code point holds the four formatting flags.
    if styles~=nil and (type(styles)~='string' or #styles~=length or styles:find('[^0-9a-f]')) then return false end
    if title~=nil then
        title=text(title)
        if not title or (utf8.len(title) or 65)>64 then return false end
    end
    level,icon=level or 'info',icon or 'megaphone'
    if not announcementTypes[level] or type(icon)~='string'
        or #icon>48 or not icon:match('^[a-z0-9%-]+$') then return false end
    TriggerClientEvent('ewe:announcement',-1,message,duration,level,icon,title,styles)
    return true
end)
