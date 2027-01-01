const {JSDOM}=require('jsdom'),fs=require('fs'),assert=require('node:assert/strict')
const dom=new JSDOM(fs.readFileSync('ewe-banking/web/index.html','utf8'),{runScripts:'outside-only'})
const w=dom.window,d=w.document,$=id=>d.getElementById(id),wait=()=>new Promise(r=>setTimeout(r,10))
const permissions={ManageLoans:true,ViewLoans:true,ApplyLoans:true,ViewBalance:true,ViewTransactions:true,Deposit:true,Withdraw:true,Transfer:true,ManageAccount:true,ManagePermissions:true,CloseAccount:true}
const a={id:1,label:'Everyday',balance:'10000',formatted:'$100.00',number:'12-1700-1234567-001',currency:'NZD',primary:true,permissions,canDefault:true,physical:true,account_type:'personal',owner_type:'character',status:'active'}
const data={accounts:[a],citizenId:'EKI33532',name:'Pat Smith',mode:'branch',location:'Fleeca',currencies:[{code:'NZD',title:'New Zealand Dollar',decimals:2},{code:'USD',title:'US Dollar',decimals:2}],defaultCurrency:'NZD',organisations:[{name:'police',title:'Police'}],terms:{personal:[30,60,90]},lending:true}
const report={score:650,rating:'Fair',min:300,max:850,change:25,nextRating:'Good',required:20,
 tiers:[{score:300,label:'Poor'},{score:580,label:'Fair'},{score:670,label:'Good'},{score:740,label:'Very good'},{score:800,label:'Exceptional'}],
 offers:[{product:'personal',currency:'NZD',eligible:true,minimum:100000,maximum:1000000,rate:15,terms:[30,60,90]},
 {product:'mortgage',currency:'NZD',eligible:false,reason:'CREDIT_SCORE_TOO_LOW',score:670}],
 active:1,paid:1,count:2,summary:{NZD:{borrowed:1100000,owing:1000000,interest:27}},products:{personal:true},lenders:{Fleeca:true},
 loans:[{id:'old',principal:100000,product:'personal',status:'paid',currency:'NZD',lender:'Fleeca',label:'Old loan',opened:1700000000,number:'12-1700-1234567-099'}]}
const timeline={points:[{issued:1700000000,score:625},{issued:1700500000,score:640},{issued:1700900000,score:650}],
 events:[{event_name:'loan_completed',reason:'Loan completed',points:10,score:650,issued:1700900000}],now:1700910000,page:0}
w.GetParentResourceName=()=>'ewe-banking'
// Exercise the actual shared renderer in its own NUI window.
const shared=new JSDOM(fs.readFileSync('ewe-ui/web/index.html','utf8'),{runScripts:'outside-only',pretendToBeVisual:true})
const ui=shared.window,panel=ui.document.querySelector('main')
ui.GetParentResourceName=()=>'ewe-ui'
ui.eval(fs.readFileSync('ewe-ui/web/context.js','utf8'))
ui.eval(['calendar','app'].map(name=>fs.readFileSync('ewe-ui/web/'+name+'.js','utf8')).join('\n'))
const actions=[],messages=[],theme={Accent:'#795cf5',Position:'center-right',Duration:4500,Colours:{success:'green',error:'red'}}
let pending=null,id=0
ui.fetch=async(_,o)=>{
 const result=JSON.parse(o.body)
 assert.equal(result.id,id)
 const resolve=pending
 pending=null
 resolve({json:async()=>({value:result.value})})
}
w.fetch=async(url,o)=>{
 const v=JSON.parse(o.body)
 if(url.endsWith('/shared')){
  assert.equal(pending,null)
  return new Promise(resolve=>{
   pending=resolve
   ui.onmessage({data:{...v,theme,id:++id}})
  })
 }
 if(url.endsWith('/notify')){
  messages.push(v)
  ui.onmessage({data:{kind:'notify',id:++id,theme,data:{title:'Banking',message:v.message,type:v.error?'error':'success'}}})
  return {json:async()=>true}
 }
 actions.push(v)
 const responses={open:data,loan:{terms:{Start:1700000000,Rate:1000},projected:[{Due:1700604800,Principal:20000,Interest:153}],
   settlement:80000,interest:[
     {period_start:1700000000,period_end:1700086400,posted_at:1700086400,principal:100000,rate:1000,amount:27},
     {period_start:1700100000,period_end:1700120000,principal:79995,rate:1000,amount:5,pending:true}
   ],payments:[{id:10,issued:1700100000,principal:20005,interest:27,source_account:1,remaining:79995}]},
   statement:[],credit:report,timeline,loans:report,quote:{Id:'q',Lender:'fleeca',Principal:100000,Currency:'NZD',AnnualInterestRate:12,TotalRepayable:101000,TotalInterest:1000,Schedule:[{Due:1700000000,Principal:100000,Interest:1000}]}}
 if(v.loan==='old') Object.assign(responses.loan,{settlement:0,totalPaid:100027,interestPaid:27,days:10,settled:1700864000,
  terms:{Start:1700000000,TermDays:30,AnnualInterestRate:10,Principal:100000,Deposit:0,Interval:7,TotalInterest:50,TotalRepayable:100050,Lender:'Fleeca'}})
 return {json:async()=>({ok:true,data:responses[v.action]??true})}
}
w.eval(['app','services'].map(name=>fs.readFileSync('ewe-banking/web/'+name+'.js','utf8')).join('\n'))
const send=()=>w.dispatchEvent(new w.MessageEvent('message',{data:{type:'open',data}}))
const submit=async()=>{panel.querySelector('form').requestSubmit();await wait()}
const pick=async label=>{
 const item=[...panel.querySelectorAll('.option')].find(b=>b.textContent.includes(label))
 assert.ok(item,label);item.click();await wait()
}
const escape=async()=>{ui.onkeydown({key:'Escape'});await wait()}
const choose=(trigger,label)=>{
 trigger.click()
 const list=ui.document.getElementById(trigger.getAttribute('aria-controls'))
 assert.ok(list?.classList.contains('choices'))
 const option=[...list.querySelectorAll('[role=option]')].find(row=>row.textContent.includes(label))
 assert.ok(option,label)
 option.click()
 assert.equal(trigger.getAttribute('aria-expanded'),'false')
}
const key=(trigger,key)=>trigger.dispatchEvent(new ui.KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}))
async function test(){
 send();await wait()
 assert.equal($('balance').textContent,'$100.00')
 assert.equal($('accounts').querySelectorAll('svg.defaultStar').length,1)
 assert.equal(d.querySelector('form'),null)
 assert.match($('identity').textContent,/EKI33532/)
 let copied
 d.execCommand=command=>{copied=d.activeElement.value;return command==='copy'}
 $('copyCitizen').click()
 assert.equal(copied,data.citizenId)
 const joint={...a,id:8,label:'Family',account_type:'joint',primary:false,canDefault:false}
 data.accounts.push(joint)
 send();await wait()
 $('accounts').querySelectorAll('button')[1].click();await wait()
 $('actions').lastChild.click()
 await pick('Manage access')
 await pick('Invite member')
 assert.match(panel.textContent,/Citizen ID/)
 panel.querySelector('input').value='abc00123'
 await submit()
 assert.equal(actions.find(x=>x.action==='share').target,'ABC00123')
 data.accounts.pop()
 send();await wait()
 $('create').click()
 assert.equal(panel.className,'input')
 const [owner,kind,currency]=panel.querySelectorAll('button[role=combobox]')
 assert.equal(currency.value,'NZD')
 choose(owner,'Police')
 assert.equal(kind.disabled,true)
 choose(owner,'Myself')
 assert.equal(kind.disabled,false)
 assert.equal(panel.querySelector('select'),null)
 kind.click()
 key(kind,'ArrowDown');key(kind,'Enter')
 assert.equal(kind.value,'savings')
 kind.click();key(kind,'Escape')
 assert.equal(panel.hidden,false)
 assert.equal(ui.document.querySelector('.choices'),null)
 choose(currency,'USD / US Dollar')
 panel.querySelector('input').value='Foreign'
 await submit()
 assert.equal(actions.find(x=>x.action==='create').currency,'USD')
 assert.match(ui.document.body.textContent,/Account opened/)
 const section=async name=>{d.querySelector('[data-section="'+name+'"]').click();await wait()}
 const svc=async label=>{
   const el=[...$('serviceContent').querySelectorAll('button')].find(b=>b.textContent.includes(label))
   assert.ok(el,label);el.click();await wait()
 }
 data.profiles=[{title:'Police',job:'police',ownerType:'government'}]
 send();await wait()
 $('services').click();await wait()
 assert.match($('serviceContent').textContent,/650/)
 assert.equal($('services').textContent,'Services')
 assert.match($('serviceIdentity').textContent,/EKI33532/)
 copied=null
 $('serviceIdentity').querySelector('button').click()
 assert.equal(copied,data.citizenId)
 assert.equal($('accountsView').textContent,'Accounts')
 assert.equal($('services').getAttribute('aria-pressed'),'true')
 const before=actions.length
 $('services').click();await wait()
 assert.equal($('serviceBody').hidden,false)
 await section('applications')
 await section('overview')
 $('accountsView').click();await wait()
 assert.equal($('accountsView').getAttribute('aria-pressed'),'true')
 assert.equal($('serviceBody').hidden,true)
 $('accountsView').click();await wait()
 assert.equal(actions.length,before)
 $('services').click();await wait()
 assert.equal(actions.length,before+1)
 $('switchProfile').click()
 choose(panel.querySelector('input[role=combobox]'),'Police')
 await submit()
 assert.equal(actions.at(-1).job,'police')
 assert.match($('switchProfile').textContent,/Police/)
 $('switchProfile').click()
 choose(panel.querySelector('input[role=combobox]'),'Pat Smith')
 await submit()
 assert.equal(actions.at(-1).job,undefined)
 await section('credit')
 assert.ok(d.querySelector('.svcGraph'))
 await svc('90D')
 assert.equal(actions.at(-1).Days,90)
 await svc('Loan completed')
 assert.match(panel.textContent,/Previous score/)
 await escape()
 await section('history')
 await svc('Filters')
 choose(panel.querySelector('.choiceTrigger'),'Settled')
 await submit()
 assert.equal(actions.at(-1).Status,'paid')
 await svc('Old loan')
 assert.match($('serviceContent').textContent,/20 days early/)
 assert.doesNotMatch($('serviceContent').textContent,/Make payment|Settle loan/)
 await svc('View agreement')
 assert.match(panel.textContent,/Fleeca/)
 await escape()
 await section('applications')
 assert.match($('serviceContent').textContent,/670/)
 await svc('Apply for a loan')
 panel.querySelector('input').value='1000'
 await submit()
 assert.equal(panel.querySelector('h2').textContent,'Loan agreement')
 assert.equal(panel.className,'alert')
 await submit()
 assert.equal(actions.find(x=>x.action==='borrow').quote,'q')
 data.recipients=[{number:'12-1700-7654321-001',currency:'NZD',label:'Jane'}]
 data.invites=[{label:'Family',account_id:8,currency:'NZD',permissions:{ViewBalance:true,DailyTransfer:500},inviter:'ADA00122'}]
 data.outgoing=[{label:'Savings',account_id:9,currency:'NZD',permissions:{CoOwner:true},owner:true,citizenId:'TST00123'}]
 send();await wait()
 $('services').click();await wait()
 await section('invites')
 await svc('Family')
 assert.match(panel.textContent,/5[.]00 NZD/)
 await pick('Accept invitation')
 assert.equal(actions.find(x=>x.action==='invite').id,8)
 await svc('Savings')
 await pick('Cancel invitation')
 await submit()
 assert.equal(actions.find(x=>x.action==='cancelInvite').target,'TST00123')
 await section('recipients')
 await svc('Jane')
 await pick('Rename')
 panel.querySelector('input').value='Jane Smith'
 await submit()
 assert.equal(actions.find(x=>x.action==='recipient').label,'Jane Smith')
 await svc('Jane')
 await pick('Transfer')
 choose(panel.querySelector('input[role=combobox]'),'Everyday')
 await submit()
 assert.equal(panel.querySelector('input[role=combobox]').value,data.recipients[0].number)
 await escape()
 console.log('Services profiles, credit chart, archives, applications, invitations and recipients passed')
 send();await wait()
 $('actions').firstChild.click()
 const target=panel.querySelector('input[role=combobox]')
 target.click()
 const options=()=>ui.document.querySelectorAll('[role=option]')
 assert.equal(options().length,1)
 assert.match(options()[0].textContent,/Jane/)
 for(const text of ['jan','17007654']){
  target.value=text;target.dispatchEvent(new ui.Event('input'))
  assert.equal(options().length,1)
  assert.match(options()[0].textContent,/Jane/)
 }
 key(target,'Enter')
 const inputs=panel.querySelectorAll('input')
 assert.equal(inputs[0].value,data.recipients[0].number)
 inputs[1].value='12.50'
 await submit()
 assert.match(panel.textContent,/Jane/)
 panel.querySelector('footer button').click();await wait()
 assert.equal(panel.querySelectorAll('input')[1].value,'12.50')
 const manual=panel.querySelector('input[role=combobox]')
 manual.value='07-1890-1111111-001'
 manual.dispatchEvent(new ui.Event('input'))
 assert.equal(options().length,0)
 await submit()
 assert.match(panel.textContent,/07-1890-1111111-001/)
 panel.querySelector('footer button').click();await wait()
 assert.equal(panel.querySelector('input[role=combobox]').value,manual.value)
 await escape()
 assert.ok(!actions.some(x=>x.action==='Transfer'))
 assert.equal(d.querySelector('main').inert,false)
 const extra={...a,id:2,label:'Savings',number:'12-1700-1234567-002',primary:false,owner_id:'3',linkedCount:1,linkedLoans:[{label:'Holiday loan'}]}
 a.owner_id='3'
 const debt={...a,id:4,owner_id:'3',account_type:'loan',number:'12-1700-1234567-004',label:'Holiday loan',primary:false,canDefault:false,
   formatted:'−$800.00',physical:false,permissions:{ViewTransactions:true,ManageAccount:true,ManageLoans:true,RepayLoans:true},
   loan:{id:'agreement',status:'active',product:'personal',principal:100000,outstanding:80000,interest:0,lender:'Fleeca',rate:10,
     settlement:80000,nextAmount:20153,next_due:1700604800,repayment:2,repaymentLabel:'Savings',canChange:true,canPay:true}}
 data.accounts.push(extra,debt)
 send();await wait()
 assert.equal($('count').textContent,'2')
 assert.match($('accounts').textContent,/Loans/)
 $('actions').firstChild.click()
 choose(panel.querySelector('input[role=combobox]'),'Holiday loan')
 panel.querySelectorAll('input')[1].value='100'
 await submit()
 assert.match(panel.textContent,/Review loan repayment/)
 await submit()
 assert.equal(actions.find(x=>x.action==='Transfer').target,debt.number)
 const selectDebt=async()=>{$('accounts').querySelector('.debt').click();await wait()}
 await selectDebt()
 assert.equal($('balance').textContent,'−$800.00')
 assert.match($('loanSummary').textContent,/20.0%/)
 assert.match($('history').textContent,/Loan repayment/)
 assert.match($('history').firstChild.textContent,/Accrued interest.*Owing 800[.]00 NZD/)
 assert.match($('history').lastChild.textContent,/Owing 1,000[.]00 NZD/)
 assert.match($('history').lastChild.textContent,/Loan issued/)
 $('eye').click()
 assert.doesNotMatch($('history').textContent,/Owing/)
 $('eye').click()
 assert.match($('history').textContent,/Owing/)
 $('filter').value='interest'
 $('filter').onchange()
 assert.equal($('history').childElementCount,2)
 assert.match($('history').lastChild.textContent,/Interest charged/)
 assert.match($('history').lastChild.textContent,/−0[.]27/)
 $('history').lastChild.click()
 await wait()
 assert.match(panel.textContent,/Annual rate.*10%/)
 assert.match(panel.textContent,/Principal.*1,000/)
 assert.match(panel.textContent,/From.*To.*Posted/)
 await escape()
 assert.doesNotMatch($('actions').textContent,/Deposit|Withdraw|Close/)
 $('actions').children[2].click();await wait()
 assert.match(panel.textContent,/201\.53/)
 await escape()
 $('actions').firstChild.click();await wait()
 choose(panel.querySelector('.choiceTrigger'),'Everyday')
 panel.querySelector('input').value='150'
 await submit();await submit()
 assert.equal(actions.find(x=>x.action==='repay').from,1)
 $('actions').lastChild.click();await wait()
 await pick('Change repayment account')
 await submit()
 assert.equal(actions.find(x=>x.action==='relink').from,1)
 $('accounts').querySelectorAll('button')[1].click();await wait()
 $('actions').lastChild.click()
 assert.match(panel.textContent,/Holiday loan/)
 assert.doesNotMatch(panel.textContent,/Close account/)
 await escape()
 console.log('Loan sidebar, activity, transfer, payment, reassignment and close protection passed')
 data.mode='atm';data.quickAmounts=[20,50];send();await wait()
 await selectDebt()
 assert.equal($('actions').querySelector('button'),null)
 assert.equal($('loanSummary').hidden,true)
 $('accounts').querySelector('button').click();await wait()
 assert.equal($('actions').children.length,1)
 $('actions').firstChild.click()
 choose(panel.querySelector('.choiceTrigger'),'50 NZD')
 await submit();await submit()
 assert.equal(actions.find(x=>x.action==='Withdraw').amount,'50')
 $('actions').firstChild.click()
 w.dispatchEvent(new w.MessageEvent('message',{data:{type:'close'}}))
 await escape()
 assert.equal(d.body.hidden,true)
 assert.equal(actions.filter(x=>x.action==='Withdraw').length,1)
 assert.equal(messages.filter(v=>v.error).length,0)
 ui.onmessage({data:{kind:'input',id:++id,theme,data:{title:'Shared picker test',fields:[
  {label:'Region',options:['North','South']},
  {label:'City',dependsOn:1,options:[],optionsByValue:{North:['Auckland'],South:['Dunedin','Nelson']}},
  {label:'Search',searchable:true,required:true,options:[{label:'Rain',value:'RAIN'},{label:'Sunny',value:'SUN'}]}
 ]}}})
 const [region,city]=panel.querySelectorAll('button[role=combobox]')
 assert.equal(city.value,'Auckland')
 choose(region,'South')
 assert.equal(city.value,'Dunedin')
 city.click();key(city,'End');key(city,'Enter')
 assert.equal(city.value,'Nelson')
 const search=panel.querySelector('input[role=combobox]')
 search.focus();search.value='rai';search.dispatchEvent(new ui.Event('input'))
 assert.equal(ui.document.querySelectorAll('[role=option]').length,1)
 key(search,'Enter')
 assert.equal(search.value,'Rain (RAIN)')
 assert.equal(panel.querySelector('button.primary').disabled,false)
 console.log('Search and dependent choices passed')
 console.log('Shared banking NUI passed account opening, conditional fields, loans, notifications, transfer review, cancellation, ATM and close')
 shared.window.close();dom.window.close()
}
test().catch(e=>{console.error(e);process.exit(1)})
