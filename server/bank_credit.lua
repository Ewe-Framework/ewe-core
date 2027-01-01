local B=EWE.Bank
local check=B.check
function B.score(subject)
    return MySQL.scalar.await('SELECT score FROM ewe_bank_credit_history WHERE subject=? ORDER BY id DESC LIMIT 1',{subject}) or B.policy.Credit.Start
end
function B.tier(score)
    for _,tier in ipairs(B.policy.Lending.Tiers) do if score>=tier.Score then return tier end end
    error('INVALID_TIER',0)
end
function B.history(subject)
    return MySQL.query.await([[SELECT reason,points,score,issued,event_name,provider FROM ewe_bank_credit_history
        WHERE subject=? ORDER BY id DESC LIMIT 50]],{subject})
end
-- Return a staged history row so repayment and score changes commit together.
function B.credit(subject,resource,ref,event,points,reason,internal,reversal)
    B.label(ref,128)
    B.label(reason,160)
    local now=os.time()
    local rule=B.policy.Credit.Events[event]
    local cooldown=rule and rule.CooldownDays
    local since=now-(cooldown or 0)*86400
    local state=MySQL.single.await([[SELECT
        EXISTS(SELECT 1 FROM ewe_bank_credit_history WHERE subject=? AND provider=? AND reference_key=?) AS repeated,
        EXISTS(SELECT 1 FROM ewe_bank_credit_history WHERE subject=? AND event_name=? AND issued>? AND points<>0) AS recent,
        (SELECT score FROM ewe_bank_credit_history WHERE subject=? ORDER BY id DESC LIMIT 1) AS current_score,
        COALESCE(SUM(IF(issued>?,points,0)),0) AS daily,COALESCE(SUM(points),0) AS monthly
        FROM ewe_bank_credit_history WHERE subject=? AND issued>? AND points>0]],
        {subject,resource,ref,subject,event,since,subject,now-86400,subject,now-30*86400})
    check(tonumber(state.repeated)==0,'DUPLICATE')
    if cooldown and tonumber(state.recent)==1 then
        check(internal,'COOLDOWN')
        points=0
    end
    if points>0 and not reversal then
        points=math.max(0,math.min(points,B.policy.Credit.DailyGain-tonumber(state.daily),
            B.policy.Credit.MonthlyGain-tonumber(state.monthly)))
    end
    local old=state.current_score or B.policy.Credit.Start
    local score=math.min(B.policy.Credit.Max,math.max(B.policy.Credit.Min,old+points))
    local data={Subject=subject,Points=score-old,Score=score,Reason=reason,Reference=ref}
    return B.query([[INSERT INTO ewe_bank_credit_history
        (subject,provider,reference_key,event_name,reason,points,score,issued) VALUES(?,?,?,?,?,?,?,?)]],
        subject,resource,ref,event,reason,data.Points,score,now),data
end
local function adjust(mode)
    return function(d,r)
        local subject=B.subject(d)
        local event,points,reason=mode,nil,d.Reason
        if mode=='event' then
            event=d.Event
            local rule=check(B.policy.Credit.Events[event],'UNKNOWN_EVENT')
            if rule.Minimum then check(B.int(d.Amount)>=rule.Minimum,'BELOW_MINIMUM') end
            points,reason=rule.Points,reason or event:gsub('_',' ')
        elseif mode=='reversal' then
            local old=check(MySQL.single.await([[SELECT id,points,event_name FROM ewe_bank_credit_history
                WHERE subject=? AND provider=? AND reference_key=?]],{subject,r,d.Reference}),'NO_EVENT')
            check(old.event_name~='reversal')
            points,reason=-old.points,reason or 'Credit event reversed'
            d.Reference='reversal:'..old.id
        else points=B.int(d.Amount,1,550)*(mode=='add' and 1 or -1) end
        local row,data=B.credit(subject,r,d.Reference,event,points,reason,false,mode=='reversal')
        check(MySQL.transaction.await({row}),'STORAGE_ERROR')
        B.notify('creditChanged',data)
        return data
    end
end
B.export('RecordCreditEvent',adjust('event'))
B.export('AddCreditScore',adjust('add'))
B.export('RemoveCreditScore',adjust('remove'))
B.export('ReverseCreditEvent',adjust('reversal'))
B.export('GetCreditScore',function(d) return B.score(B.subject(d)) end)
B.export('GetCreditRating',function(d) return B.tier(B.score(B.subject(d))).Rating end)
B.export('GetCreditHistory',function(d) return B.history(B.subject(d)) end)
