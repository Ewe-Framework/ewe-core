-- All allocation calls run under Services.run's single writer.
local S=EWE.Services
local check,q=S.check,S.query
local N={}
EWE.BankNumbers=N

local function owner(kind,id,token,joint)
    return joint and 'joint:'..token or kind..':'..id
end

local function holderDigits(key)
    local digits=MySQL.scalar.await('SELECT digits FROM ewe_bank_holders WHERE holder=?',{key})
    if digits then return digits end
    for _=1,100 do
        digits=tostring(math.random(1000000,9999999))
        if MySQL.update.await('INSERT IGNORE INTO ewe_bank_holders VALUES(?,?)',{key,digits})==1 then return digits end
    end
    error('HOLDER_LIMIT',0)
end

local function record(token,number,key,seq,bank,branch)
    return q('INSERT INTO ewe_bank_numbers VALUES(?,?,?,?,?,?,?)',
        token,number,(number:gsub('%D','')),key,seq,bank,branch)
end

function N.stage(policy,queries,token,kind,id,joint,bank,branch)
    bank,branch=bank or policy.DefaultBank,branch or policy.DefaultBranch
    local brand=check(policy.Banks[bank])
    local prefix=brand.Code..check(brand.Branches[branch])
    local key=owner(kind,id,token,joint)
    local digits=holderDigits(key)
    local seq=MySQL.scalar.await('SELECT COALESCE(MAX(suffix),0) FROM ewe_bank_numbers WHERE holder=?',{key})
    for _,entry in ipairs(queries) do
        if entry.query:find('INSERT INTO ewe_bank_numbers',1,true) and entry.values[4]==key then
            seq=math.max(seq,entry.values[5])
        end
    end
    repeat
        seq=seq+1
        check(seq<=999,'ACCOUNT_LIMIT')
        local raw=prefix..digits..('%03d'):format(seq)
        local i=0
        local number=policy.Mask:gsub('[#%d]',function(c)
            i=i+1
            return c=='#' and raw:sub(i,i) or c
        end)
        if not MySQL.scalar.await('SELECT 1 FROM ewe_bank_numbers WHERE digits=?',{(number:gsub('%D',''))}) then
            queries[#queries+1]=record(token,number,key,seq,bank,branch)
            return number
        end
    until false
end

function N.start(p,changes)
    local mask=p.Mask
    check(type(mask)=='string' and #mask<=40 and mask:match('^[#%d %-]+$')
        and mask:gsub('[ %-]',''):match('^[#%d][#%d][#%d][#%d][#%d][#%d]##########$'),'INVALID_MASK')
    for _,b in pairs(p.Banks) do
        check(S.label(b.Name,80))
        check(b.Code:match('^%d%d$'))
        for _,code in pairs(b.Branches) do check(code:match('^%d%d%d%d$')) end
    end
    check(p.Banks[p.DefaultBank].Branches[p.DefaultBranch])
    local saved=MySQL.scalar.await("SELECT setting FROM ewe_bank_settings WHERE name='default_currency'")
    check(not saved or saved==p.DefaultCurrency,'DEFAULT_CURRENCY_LOCKED')
    if not saved then
        changes[#changes+1]=q("INSERT INTO ewe_bank_settings VALUES('default_currency',?)",p.DefaultCurrency)
    end
end
