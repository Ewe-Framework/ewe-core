-- Public IDs are permanent. Numeric character keys remain internal to core.
local C={}
EWE.CitizenIDs=C
local byCharacter,reserved={},{}
local alphabet={}
local function validate(pool,pattern)
    assert(type(pool)=='string' and pool:match(pattern),'Invalid Config.CitizenID alphabet')
    local seen={}
    for c in pool:gmatch('.') do
        assert(not seen[c],'Duplicate character in Config.CitizenID alphabet')
        seen[c]=true
    end
end
local function configure()
    local cfg=Config.CitizenID
    validate(cfg.Letters,'^[A-Z]+$')
    validate(cfg.Numbers,'^[0-9]+$')
    local mask=cfg.Format
    assert(type(mask)=='string' and #mask<=64 and mask:match('^[!-~]+$') and mask:find('[A#]'),
        'Config.CitizenID.Format needs a placeholder and up to 64 printable ASCII characters without spaces')
    alphabet={}
    for c in mask:gmatch('.') do
        alphabet[#alphabet+1]=c=='A' and cfg.Letters or c=='#' and cfg.Numbers or c:upper()
    end
end

-- Random starting point followed by a full wraparound probe. This also
-- terminates predictably for a small custom mask with no free values.
local function reserve()
    local pos,chars={},{}
    for i,pool in ipairs(alphabet) do pos[i]=math.random(#pool) end
    local first
    while true do
        for i,pool in ipairs(alphabet) do chars[i]=pool:sub(pos[i],pos[i]) end
        local value=table.concat(chars)
        assert(value~=first,'Citizen ID space exhausted. Expand Config.CitizenID.Format.')
        if not reserved[value] then
            reserved[value]=true
            return value
        end
        first=first or value
        for i=#alphabet,1,-1 do
            pos[i]=pos[i]%#alphabet[i]+1
            if pos[i]~=1 then break end
        end
    end
end

function C.start()
    configure()
    byCharacter,reserved={},{}
    for _,row in ipairs(MySQL.query.await('SELECT id,citizen_id FROM ewe_characters')) do
        byCharacter[row.id]=row.citizen_id
        reserved[row.citizen_id]=true
    end
end

function C.create(account,slot,identity,appearance)
    -- Reserve before yielding so concurrent creators cannot choose the same ID.
    local value=reserve()
    local ok,id=pcall(MySQL.insert.await,[[INSERT INTO ewe_characters
        (account_id,slot,identity_data,appearance,citizen_id) VALUES (?,?,?,?,?)]],
        {account,slot,json.encode(identity),json.encode(appearance),value})
    if not ok or not id or id==0 then
        reserved[value]=nil
        error(ok and 'Character insert failed' or id,0)
    end
    byCharacter[id]=value
    return id
end

exports('GetCitizenID',function(src)
    local session=EWE.Sessions[src]
    if session and session.state=='ready' then return session.current.citizenId end
end)
exports('GetCitizenIDByCharacterID',function(id) return byCharacter[id] end)
exports('GetCharacterByCitizenID',function(value)
    if type(value)~='string' or #value>128 then return end
    value=value:match('^%s*(.-)%s*$'):upper()
    if not reserved[value] then return end
    local row=MySQL.single.await([[SELECT id,citizen_id AS citizenId,identity_data
        FROM ewe_characters WHERE citizen_id=? AND deleted_at IS NULL]],{value})
    if row then
        return {id=row.id,citizenId=row.citizenId,identity=json.decode(row.identity_data)}
    end
end)
