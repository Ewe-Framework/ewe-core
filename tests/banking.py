"""Integration test using a disposable localhost MariaDB and simulated FiveM natives.
Run from the EWE directory. Requires lupa, pymysql and EWE_TEST_PORT.
Only use an isolated MariaDB with ewe_banking_test_db in its data directory name.
A fresh, uniquely named database is created for each run and retained for inspection.
"""
from banking_fixture import lua, load

lua.execute("""
assert(expect(core:EnsureDefaultAccount(1))==1)
assert(core:GetAccessibleAccounts(1)[1].number:match('^12%-1700%-%d+%-001$'))
assert(core:GetAccountBalance(1)=='0')
assert(core:GetCurrency('NZD').Provider=='ewe-banking')
local b=expect(core:EnsureDefaultAccount(2))
local usd=expect(core:OpenBankAccount(2,'personal','Foreign','USD','pacific','main'))
assert(core:GetAccessibleAccounts(2)[2].number:match('^07%-1890%-%d+%-002$'))
assert(not core:SetDefaultAccount(2,usd))
assert(not core:GetDefaultAccount(2,'USD'))
local joint=expect(core:OpenBankAccount(2,'joint','family','NZD'))
expect(core:ShareBankAccount(2,joint,1,{ViewBalance=true,DailyTransfer=500}))
assert(core:BankContacts(1).invites[1].permissions.DailyTransfer==500)
assert(core:BankContacts(2).outgoing[1].character_id==1)
assert(not core:CancelBankInvite(1,joint,1))
expect(core:CancelBankInvite(2,joint,1))
assert(#core:BankContacts(1).invites==0)
expect(core:ShareBankAccount(2,joint,1,{CoOwner=true}))
assert(not core:HasAccountPermission(joint,1,'Withdraw'))
expect(core:AnswerBankInvite(1,joint,true))
assert(core:HasAccountPermission(joint,1,'Withdraw'))
assert(expect(core:CloseAccount(2,joint))=='PENDING')
expect(core:CloseAccount(1,joint))
assert(core:GetAccount(joint).status=='closed')
expect(core:CreditAccount(1,5000000))
expect(core:BankPayment(1,'Transfer',1,b,'10000','ref-1'))
assert(not core:BankPayment(1,'Transfer',1,usd,'100','ref-2'))
assert(core:GetAccountBalance(b)=='10000')
local savings=expect(core:OpenBankAccount(1,'savings','save','NZD'))
expect(core:CreditAccount(savings,1000000))
Bank.processInterest()
local now=os.time()
os.time=function() return now+86400*2 end
Bank.processInterest()
Bank.processInterest()
local balance=core:GetAccountBalance(savings)
assert(tonumber(balance)>1000000)
Bank.processInterest()
assert(core:GetAccountBalance(savings)==balance)
os.time=function() return now end
print('defaults, account numbers, invitations, transfers, interest passed')
invoking='ewe-housing'
local d={CharacterId=1,Amount=10000000,Event='property_purchase_full',Reference='house1'}
assert(expect(bank.RecordCreditEvent(d)).Score==665)
assert(not bank.RecordCreditEvent(d))
assert(expect(bank.ReverseCreditEvent(d)).Score==650)
assert(not bank.ReverseCreditEvent(d))
print('credit passed')
local j={Name='luxury',Type='business',Title='Luxury',BusinessAccounts={'Operating','Payroll'},Provider='ewe-banking'}
EWE.Jobs.jobs.luxury=j
expect(EWE.Services.run(EWE.Finance.provision,j))
local dest=core:GetAccounts('business','luxury')[1].id
invoking='ewe-dealerships'
local req={Borrower={Type='character',Id=1},Merchant={Type='business',Id='luxury'},Product='vehicle',Currency='NZD',PurchasePrice=1500000,Deposit=300000,TermDays=30}
local eligible=expect(bank.CheckLoanEligibility(req))
assert(eligible.AvailableCredit==2000000)
local t=expect(bank.GetLoanQuote(req))
local other=expect(bank.GetLoanQuote({Borrower=req.Borrower,Merchant=req.Merchant,
    Product='vehicle',Currency='NZD',Lender='pacific',PurchasePrice=1500000,Deposit=300000,TermDays=30}))
local sale={QuoteId=t.Id,DestinationAccount=dest,RepaymentAccount=1,Reference='sale'}
assert(not bank.CreateLoan(sale))
source=1
events['ewe:banking:acceptQuote'](t.Id)
local before=tonumber(core:GetAccountBalance(1))
expect(bank.CreateLoan(sale))
assert(expect(bank.GetLoanByReference({Reference='sale'})).id==t.Id)
assert(tonumber(core:GetAccountBalance(1))==before-300000)
assert(core:GetAccountBalance(dest)=='1500000')
assert(not bank.CreateLoan(sale))
events['ewe:banking:acceptQuote'](other.Id)
sale.QuoteId=other.Id sale.Reference='sale2'
assert(not bank.CreateLoan(sale))
os.time=function() return now+7*86400 end
Bank.processLoans()
assert(expect(bank.GetLoanBalance({Id=t.Id}))<1200000)
local first=expect(bank.GetLoanPayments({Id=t.Id}))[1]
assert(first.interest==t.Schedule[1].Interest and first.principal==t.Schedule[1].Principal)
expect(bank.SettleLoan({Id=t.Id,Reference='finish'}))
assert(expect(bank.GetLoanBalance({Id=t.Id}))==0)
local summary=expect(bank.GetLoanSummary({CharacterId=1})).NZD
assert(summary.borrowed==1200000 and summary.owing==0 and summary.interest==first.interest)
local archive=expect(bank.GetLoanHistory({CharacterId=1,Status='paid',Search='vehicle'}))
assert(archive.count==1 and archive.loans[1].principal==1200000)
local report=expect(bank.GetCreditReport({CharacterId=1}))
assert(report.score==expect(bank.GetCreditScore({CharacterId=1})) and #report.offers==3)
for _,offer in ipairs(report.offers) do assert(offer.currency=='NZD') end
local usdOk,usdError=bank.CheckLoanEligibility({CharacterId=1,Product='personal',Currency='USD'})
assert(not usdOk and usdError=='UNSUPPORTED_CURRENCY')
j.Title='New dealership name'
local agreement=expect(bank.GetLoanAgreement({Id=t.Id}))
j.Title='Luxury'
assert(agreement.Merchant=='Luxury' and agreement.RepaymentNumber==core:GetBankAccountNumber(1))
local record=expect(bank.GetLoanStatement({Id=t.Id}))
assert(record.totalPaid==1200000+first.interest and record.days==7 and record.settled)
local eventsPage=expect(bank.GetCreditTimeline({CharacterId=1,Days=30}))
assert(#eventsPage.points>1 and #eventsPage.events>0)
print('credit reports, timeline, archive, agreements and currency totals passed')
print('consent, merchant payout, cross-lender limit, scheduled payment and settlement passed')
""")

lua.execute("""
local old=core:GetAccessibleAccounts(2)[1].number
local confirmed=expect(core:BankLoanRequest(1,{action='quote',id=1,amount='1000',term=30},{Bank='fleeca'}))
expect(core:BankLoanRequest(1,{action='borrow',id=1,quote=confirmed.Id},{Bank='fleeca'}))
expect(bank.SettleLoan({Id=confirmed.Id,Reference='branch-settlement'}))
assert(core:GetBankAccountNumber(core:GetDefaultAccount(2))==old)
Config.AccountNumberFormat='07-1890-#######-###'
Config.Currencies.EUR={Title='Euro',Decimals=2}
assert(load(LoadResourceFile('ewe-banking','server/main.lua')))()
threads[#threads]()
assert(core:GetAccessibleAccounts(2)[1].number==old)
local euro=expect(core:OpenBankAccount(2,'personal','Euro','EUR'))
assert(core:GetAccessibleAccounts(2)[3].number:match('^07%-1890%-%d+%-003$'))
assert(core:ResolveBankNumber(old)==core:GetDefaultAccount(2))
source=2
events['ewe:bank:request']({request=1,action='open'})
assert(response[4] and #response[5].accounts==3)
local t=expect(bank.GetLoanQuote({CharacterId=2,Merchant={Type='business',Id='luxury'},Product='vehicle',Currency='NZD',PurchasePrice=1500000,Deposit=300000,TermDays=30}))
events['ewe:banking:acceptQuote'](t.Id)
local dealer=core:GetAccounts('business','luxury')[1].id
local sale={QuoteId=t.Id,RepaymentAccount=core:GetDefaultAccount(2),DestinationAccount=dealer,Reference='broke'}
local ok,why=bank.CreateLoan(sale)
assert(not ok and why=='INSUFFICIENT_FUNDS',why)
assert(core:GetAccountBalance(dealer)=='1500000' and #expect(bank.GetBorrowerLoans({CharacterId=2}))==0)
expect(core:CreditAccount(sale.RepaymentAccount,300000))
sale.DestinationAccount=1
assert(not bank.CreateLoan(sale))
sale.DestinationAccount=dealer
expect(bank.CreateLoan(sale))
local start=os.time()
os.time=function() return start+10*86400 end
Bank.processLoans()
assert(expect(bank.GetLoan({Id=t.Id})).status=='overdue')
local score=expect(bank.GetCreditScore({CharacterId=2}))
Bank.processLoans()
assert(expect(bank.GetCreditScore({CharacterId=2}))==score)
os.time=function() return start+23*86400 end
Bank.processLoans()
assert(expect(bank.GetLoan({Id=t.Id})).status=='defaulted')
assert(not bank.CheckLoanEligibility({CharacterId=2,Product='personal'}))
print('fixed prefixes, added currency, branch response, failed purchase rollback, arrears and default passed')
resource='ewe-core'
invoking='ewe-crypto'
expect(bank.RegisterCurrency('BTC',{Title='Bitcoin',Decimals=8}))
local wallet=expect(bank.CreateAccount({Owner={Type='character',Id=2},Type='crypto',Name='Wallet',Currency='BTC'}))
assert(#core:GetAccessibleAccounts(2)==4)
assert(not core:RenameAccount(2,wallet,'no'))
assert(not core:BankPayment(2,'Transfer',sale.RepaymentAccount,wallet,10,'ref3'))
invoking='ewe-police'
expect(bank.RegisterJobType('government',{Title='Government'}))
expect(bank.RegisterJob('police',{Type='government',Title='Police',BusinessAccounts={'Operating','Payroll'},Roles={boss={Title='Chief',Rank=1,Permissions={ManageFunds=true}},officer={Title='Officer',Rank=2,Permissions={BankViewBalance=true}}},Permissions={BankViewBalance={Title='Balance'},BankViewLoans={Title='View loans'}}}))
EWE.Jobs.employees.police[1]={Role='boss',Overrides={}}
EWE.Jobs.employees.police[2]={Role='officer',Overrides={}}
local gov=core:GetAccounts('government','police')
assert(#gov==2)
assert(core:HasAccountPermission(gov[1].id,1,'Transfer'))
assert(not core:HasAccountPermission(gov[1].id,2,'Transfer'))
assert(core:HasAccountPermission(gov[1].id,2,'ViewBalance'))
expect(core:ShareBankAccount(1,gov[1].id,2,{ViewBalance=false}))
assert(not core:HasAccountPermission(gov[1].id,2,'ViewBalance'))
expect(core:OpenBankAccount(1,'personal','Budget','USD',nil,nil,'police'))
assert(not core:OpenBankAccount(2,'personal','Budget','USD',nil,nil,'police'))
print('crypto isolation, government provisioning, restricted roles passed')
local g=expect(bank.GetLoanQuote({Subject={Type='government',Id='police'},Product='business',Principal=100000,TermDays=60}))
source=1
events['ewe:banking:acceptQuote'](g.Id)
local opened=expect(bank.CreateLoan({QuoteId=g.Id,RepaymentAccount=gov[1].id,Reference='government'}))
assert(core:HasAccountPermission(opened.LoanAccountId,1,'ViewLoans'))
assert(not core:HasAccountPermission(opened.LoanAccountId,2,'ViewLoans'))
assert(not core:BankPayment(2,'Transfer',gov[1].id,opened.LoanAccountId,50,'unauthorized'))
EWE.Jobs.employees.police[2].Overrides.BankViewLoans=true
assert(core:HasAccountPermission(opened.LoanAccountId,2,'ViewLoans'))
expect(core:ShareBankAccount(1,gov[1].id,2,{ViewLoans=false}))
local restricted=expect(core:BankLoanRequest(2,{action='credit',ownerType='government',job='police'},{}))
assert(#restricted.loans==0)
assert(not core:HasAccountPermission(opened.LoanAccountId,2,'ViewLoans'))
expect(core:BankPayment(1,'Transfer',gov[1].id,opened.LoanAccountId,5000,'debt-test'))
assert(expect(bank.GetLoanBalance({Id=g.Id}))==95000)
expect(bank.SettleLoan({Id=g.Id,Reference='settlement'}))
assert(core:GetAccount(opened.LoanAccountId).status=='closed')
assert(not core:BankLoanRequest(2,{action='loan',ownerType='government',job='police',loan=g.Id},{}))
assert(expect(core:BankLoanRequest(2,{action='loans',ownerType='government',job='police'},{})).count==0)
assert(expect(core:BankLoanRequest(1,{action='loans',ownerType='government',job='police'},{})).count==1)
print('organisation loan permissions, repayment and automatic closure passed')
handlers.onResourceStop('ewe-banking')
assert(core:GetDefaultCurrency()=='NZD')
local acct=core:GetDefaultAccount(1)
expect(core:AddMoney(1,'bank',300))
expect(core:RemoveMoney(1,'bank',300))
local t=expect(bank.GetLoanQuote({CharacterId=1,Product='personal',Principal=100000,TermDays=30}))
source=1
events['ewe:banking:acceptQuote'](t.Id)
expect(bank.CreateLoan({QuoteId=t.Id,Reference='offline',RepaymentAccount=acct}))
offlineLoan=t.Id
print('banking shutdown, core payments and standalone loan issuance passed')
""")
for path in ['server/services','server/jobs','server/bank_numbers','server/finances','server/bank_services','server/bank_credit','server/bank_loan_accounts','server/bank_loans','server/bank_reports','server/bank_interest']:load('ewe-core/'+path+'.lua')
lua.execute("""
EWE.Services.start()
assert(core:BankingReady() and core:GetDefaultCurrency()=='NZD')
assert(core:GetAccountBalance(1)~='0')
handlers['ewe:player:ready'](3)
assert(core:GetDefaultAccount(3))
local now=os.time()
os.time=function() return now+7*86400 end
EWE.Bank.processLoans()
assert(expect(bank.GetLoanBalance({Id=offlineLoan}))<100000)
exports.inv={CommitCash=function(_,src,char,item,n,changes)
 assert(item=='cash' or item=='cash_usd')
 return MySQL.transaction.await(changes)
end}
EWE.Inventory='inv'
local account=core:GetDefaultAccount(1)
for i=1,2 do expect(core:BankPayment(1,'Withdraw',account,nil,200000,'atm-'..i,nil,true)) end
local ok,why=core:BankPayment(1,'Withdraw',account,nil,200000,'atm-3',nil,true)
assert(not ok and why=='LIMIT',why)
assert(not core:BankPayment(1,'Withdraw',account,nil,1,'fraction'))
expect(core:BankPayment(1,'Deposit',account,nil,100,'deposit'))
print('cold restart without interface, new character, autopay, cash denomination and ATM limits passed')
local snapshot=decode(encode(EWE.Bank.policy))
snapshot.Currencies.CAD={Title='Canadian Dollar',Decimals=2,Cash={Item='cash',Value=100}}
assert(not core:RegisterBankingProvider(snapshot))
assert(not core:CurrencyExists('CAD') and core:GetDefaultCurrency()=='NZD')
snapshot=decode(encode(EWE.Bank.policy))
local reserve=core:GetDefaultAccount(3)
expect(core:CreditAccount(reserve,200000))
snapshot.Banks.fleeca.Reserves={NZD=reserve}
expect(core:RegisterBankingProvider(snapshot))
local quote=expect(bank.GetLoanQuote({CharacterId=1,Product='personal',Principal=100000,TermDays=30}))
source=1
events['ewe:banking:acceptQuote'](quote.Id)
expect(bank.CreateLoan({QuoteId=quote.Id,RepaymentAccount=account,Reference='reserve-test'}))
assert(core:GetAccountBalance(reserve)=='100000')
expect(bank.SettleLoan({Id=quote.Id,Reference='settlement'}))
assert(core:GetAccountBalance(reserve)=='200000')
print('rejected conflicting cash config without changing policy, reserve funding and repayment passed')
""")

lua.execute("""
local acct=core:GetDefaultAccount(1)
local alt=expect(core:OpenBankAccount(1,'personal','Extra','NZD'))
local replacement=expect(core:OpenBankAccount(1,'personal','New autopay','NZD'))
local fx=expect(core:OpenBankAccount(1,'personal','Foreign','USD'))
local t=expect(bank.GetLoanQuote({CharacterId=1,Product='personal',Principal=100000,TermDays=30}))
source=1
events['ewe:banking:acceptQuote'](t.Id)
local created=expect(bank.CreateLoan({QuoteId=t.Id,RepaymentAccount=acct,Reference='loan-test',Metadata={DisplayName='Trip'}}))
local id=created.LoanAccountId
local a=core:GetLoanAccount(t.Id)
assert(a.id==id and a.number==created.LoanAccountNumber and a.label=='Trip')
assert(core:GetLoanByAccount(id).id==t.Id and core:IsLoanAccount(id))
assert(core:ResolveBankNumber(a.number)==id and core:GetAccountBalance(id)=='0')
assert(not core:CreditAccount(id,10) and not core:DebitAccount(id,1))
assert(not core:BankPayment(1,'Deposit',id,nil,100,'deposit-loan'))
assert(not core:BankPayment(1,'Withdraw',id,nil,100,'withdraw-loan'))
assert(not core:BankPayment(1,'Transfer',id,acct,100,'outbound-loan'))
assert(not core:BankPayment(1,'Transfer',fx,id,100,'currency'))
assert(not core:BankPayment(2,'Transfer',core:GetDefaultAccount(2),id,100,'third-party'))
assert(not core:SetDefaultAccount(1,id) and not core:CloseAccount(1,id))
assert(not core:CreateAccount({Owner={Type='character',Id=1},Type='loan',Name='Fake'}))
assert(not core:SetLoanRepaymentAccount(2,t.Id,alt))
assert(not core:SetLoanRepaymentAccount(1,t.Id,fx))
assert(not core:SetLoanRepaymentAccount(1,t.Id,core:GetDefaultAccount(2)))
assert(not core:SetLoanRepaymentAccount(1,t.Id,id))
expect(core:SetLoanRepaymentAccount(1,t.Id,alt))
expect(core:SetLoanRepaymentAccount(1,offlineLoan,alt))
assert(#core:GetLinkedLoans(alt)==2)
assert(not core:CanCloseAccount(1,alt) and not core:CloseAccount(1,alt))
expect(core:BankLoanRequest(1,{action='relink',loan=t.Id,from=replacement},{}))
assert(#core:GetLinkedLoans(alt)==1 and not core:CloseAccount(1,alt))
expect(core:SetLoanRepaymentAccount(1,offlineLoan,acct))
expect(core:CanCloseAccount(1,alt))
expect(core:CloseAccount(1,alt))
assert(not core:CloseAccount(1,replacement))
local before=tonumber(core:GetAccountBalance(acct))
local now=created.Start
local function charges()
    return expect(bank.GetLoanInterest({Id=t.Id}))
end
local function reconcile()
    local total=created.Principal
    for _,i in ipairs(charges()) do total=total+i.amount end
    for _,p in ipairs(expect(bank.GetLoanPayments({Id=t.Id}))) do total=total-p.principal-p.interest end
    assert(total==expect(bank.GetSettlementQuote({Id=t.Id})))
end
os.time=function() return now+43200 end
assert(#charges()==1 and charges()[1].pending)
assert(charges()[1].amount==created.Principal*created.Rate//7300000)
reconcile()
os.time=function() return now+86400+21600 end
EWE.Bank.processLoans()
EWE.Bank.processLoans()
assert(MySQL.scalar.await('SELECT COUNT(*) FROM ewe_loan_interest WHERE loan_id=?',{t.Id})==1)
local history=expect(core:BankLoanRequest(1,{action='loan',loan=t.Id},{})).interest
assert(#history==2 and history[1].pending and not history[2].pending)
assert(history[2].period_start==now and history[2].period_end==now+86400)
assert(history[2].principal==created.Principal and history[2].rate==created.Rate)
reconcile()
assert(not core:BankPayment(1,'Transfer',replacement,id,'20000','no-funds'))
assert(charges()[1].pending)
expect(core:BankPayment(1,'Transfer',acct,id,'20000','part-payment'))
assert(#charges()==2 and not charges()[1].pending)
reconcile()
assert(not core:BankPayment(1,'Transfer',acct,id,'20000','part-payment'))
assert(not core:BankPayment(1,'Transfer',acct,id,999999,'overpay'))
local detail=expect(bank.GetLoanPayments({Id=t.Id}))[1]
assert(detail.source_account==acct and detail.interest>0 and detail.principal+detail.interest==20000)
assert(tonumber(core:GetAccountBalance(acct))==before-20000)
assert(core:GetLoanByAccount(id).repayment==replacement)
expect(core:RenameAccount(1,id,'Trip loan'))
local sidebar
for _,entry in ipairs(core:GetAccessibleAccounts(1)) do
 if entry.id==id then sidebar=entry end
end
assert(sidebar.loan.id==t.Id and sidebar.loan.repayment==replacement and sidebar.label=='Trip loan')
assert(sidebar.formatted:find('−') and not sidebar.permissions.Transfer and not sidebar.physical)
local projected=expect(core:BankLoanRequest(1,{action='loan',loan=t.Id},{})).projected
assert(projected[1].Principal+projected[1].Interest==sidebar.loan.nextAmount)
local sum=0
for _,row in ipairs(projected) do sum=sum+row.Principal end
assert(sum==sidebar.loan.outstanding)
expect(core:CreditAccount(replacement,sidebar.loan.nextAmount))
os.time=function() return now+7*86400 end
EWE.Bank.processLoans()
assert(core:GetAccountBalance(replacement)=='0')
assert(expect(bank.GetLoanPayments({Id=t.Id}))[1].source_account==replacement)
assert(#charges()==8 and not charges()[1].pending)
assert(charges()[1].principal==sidebar.loan.outstanding)
reconcile()
local policy=EWE.Bank.policy.Lending.InterestPosting
policy.IntervalHours=12
policy.PostOnRepayment=false
os.time=function() return now+7*86400+10800 end
expect(core:BankPayment(1,'Transfer',acct,id,'1000','another-payment'))
assert(charges()[1].pending)
reconcile()
os.time=function() return now+7*86400+54000 end
EWE.Bank.processLoans()
assert(#charges()==11 and charges()[1].pending and not charges()[2].pending and not charges()[3].pending)
local settlement=expect(bank.GetSettlementQuote({Id=t.Id}))
expect(core:TransferMoney(acct,id,settlement,{Reference='finish-transfer'}))
reconcile()
assert(#charges()==11 and not charges()[1].pending)
-- Rebuild the activity from retained receipts without changing the paid agreement.
MySQL.update.await('DELETE FROM ewe_loan_interest WHERE loan_id=?',{t.Id})
reconcile()
assert(#charges()>0 and core:GetLoanByAccount(id).status=='paid')
print('interest posting, downtime recovery, receipts, rounding, rollback and settlement reconciliation passed')
assert(core:GetLoanAccount(t.Id).status=='closed' and not core:ResolveBankNumber(a.number))
assert(#core:GetLinkedLoans(replacement)==0)
expect(core:CloseAccount(1,replacement))
print('loan protections, multiple links, interest, transfer, independent autopay and settlement passed')
local archived=expect(core:BankLoanRequest(1,{action='loan',loan=t.Id},{}))
assert(archived.terms.RepaymentNumber==core:GetBankAccountNumber(acct))
assert(archived.status=='paid' and not archived.canRepay and archived.account.number==a.number)
assert(core:GetAccount(replacement).status=='closed')
assert(not core:BankLoanRequest(2,{action='loan',loan=t.Id},{}))
local now=os.time()
for i=1,65 do
    MySQL.update.await([[INSERT INTO ewe_bank_credit_history
        (subject,provider,reference_key,event_name,reason,points,score,issued)
        VALUES('character:3','test',?,'test','Test adjustment',1,?,?)]],
        {tostring(i),650+i,now-(65-i)*86400})
end
local all=expect(bank.GetCreditTimeline({CharacterId=3,Days=0,Page=5}))
assert(#all.events==5 and not all.more and #all.points==66)
assert(all.events[5].score==651 and all.points[1].score==650)
local recent=expect(core:BankLoanRequest(3,{action='timeline',Days=7},{}))
assert(#recent.events==8 and recent.points[1].score==707)
assert(not bank.GetCreditTimeline({CharacterId=3,Days=8}))
for i=1,14 do
    local terms=expect(bank.GetLoan({Id=t.Id})).terms
    terms.Id=MySQL.scalar.await('SELECT UUID()')
    terms.Subject='character:3'
    terms.Currency=i==1 and 'USD' or 'NZD'
    local changes={}
    Bank.stageLoanAccount(terms,changes)
    changes[#changes+1]=Bank.query("UPDATE ewe_financial_accounts SET status='closed' WHERE account_number=?",terms.Id)
    changes[#changes+1]=Bank.query([[INSERT INTO ewe_bank_loans
        (id,borrower,merchant,provider,reference_key,product,lender,currency,repayment,principal,outstanding,status,next_due,terms)
        SELECT ?,?,merchant,provider,?,product,lender,?,repayment,principal,0,'paid',next_due,?
        FROM ewe_bank_loans WHERE id=?]],terms.Id,terms.Subject,'history-'..i,terms.Currency,json.encode(terms),t.Id)
    EWE.Services.commit(changes)
end
local page=expect(bank.GetLoanHistory({CharacterId=3,Page=1}))
assert(#page.loans==2 and page.count==14 and not page.more)
assert(page.summary.USD.borrowed==100000 and page.summary.NZD.borrowed==1300000)
assert(expect(core:BankLoanRequest(3,{action='loans',Currency='USD',From=created.Start,To=created.Start+1},{})).count==1)
assert(expect(bank.GetLoanHistory({CharacterId=3,To=created.Start})).count==0)
print('closed account archive, 65-event history, date ranges, pagination and currency isolation passed')
""")
