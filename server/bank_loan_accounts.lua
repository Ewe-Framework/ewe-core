-- Loan UUIDs double as the unique internal account tokens. Only the agreement
-- carries debt. Financial account balances remain zero and cannot be posted to.
local B,F,J,S=EWE.Bank,EWE.Finance,EWE.Jobs,EWE.Services
local check,q=B.check,B.query
local function settings() return B.policy.Lending.Accounts end
local names={vehicle='Vehicle finance',mortgage='Mortgage',personal='Personal loan',business='Business loan'}

function B.jobLoanRights(char,job)
    local function has(key) return J.has(char,job,key) end
    local all=has('ManageFunds')
    local manage=all or has('BankManageLoans')
    local repay=all or has('BankRepayLoans')
    local apply=all or has('BankApplyLoans')
    return {ViewLoans=manage or repay or apply or has('BankViewLoans'),
        ManageLoans=manage,RepayLoans=repay,ApplyLoans=apply}
end

function B.loanRights(a,char)
    local p
    if a.owner_type=='character' then
        if a.owner_id~=tostring(char) then return {} end
        p={ViewLoans=true,ManageLoans=true,RepayLoans=true}
    else
        local linked=F.account(B.readLoan(a.account_number).repayment)
        if not linked or linked.account_type=='loan' then return {} end
        local access=F.rights(linked,char)
        if not access.ViewLoans then return {} end
        p={ViewLoans=true,RepayLoans=access.RepayLoans,ManageLoans=access.ManageLoans}
    end
    p.ViewBalance,p.ViewTransactions=p.ViewLoans,p.ViewLoans
    p.ManageAccount=p.ManageLoans and settings().AllowRenaming~=false
    return p
end

function B.stageLoanAccount(t,changes)
    local kind,id=t.Subject:match('^([^:]+):(.+)$')
    local policy=B.policy
    local lender=t.Lender
    local bank=check(policy.Banks[lender],'UNKNOWN_BANK')
    local branch=bank.Branches[t.Branch] and t.Branch or bank.DefaultBranch
    if not branch and bank.Branches[policy.DefaultBranch] then branch=policy.DefaultBranch end
    if not branch then
        for name in pairs(bank.Branches) do if not branch or name<branch then branch=name end end
    end
    local label=t.Metadata and t.Metadata.DisplayName
    if not S.label(label,80) then label=names[t.Product] or t.Product..' loan' end
    changes[#changes+1]=q([[INSERT INTO ewe_financial_accounts
        (account_number,owner_type,owner_id,account_type,currency,label,metadata)
        VALUES(?,?,?,'loan',?,?,'{}')]],t.Id,kind,id,t.Currency,label)
    return EWE.BankNumbers.stage(policy,changes,t.Id,kind,id,false,lender,branch)
end

function B.loanAccount(id)
    return MySQL.single.await([[SELECT a.id,a.label,a.status,a.currency,n.public_number AS number
        FROM ewe_financial_accounts a JOIN ewe_bank_numbers n ON n.token=a.account_number
        WHERE a.account_type='loan' AND a.account_number=?]],{id})
end
function B.linkedLoans(id)
    return MySQL.query.await([[SELECT l.id,l.status,a.id AS account_id,a.label,n.public_number AS number
        FROM ewe_bank_loans l JOIN ewe_financial_accounts a ON a.account_number=l.id
        JOIN ewe_bank_numbers n ON n.token=l.id WHERE l.repayment=? AND l.status<>'paid']],{id})
end
exports('GetLoanAccount',B.loanAccount)
exports('GetLinkedLoans',B.linkedLoans)
exports('IsLoanAccount',function(id)
    local a=F.account(id)
    return a~=nil and a.account_type=='loan'
end)

function B.canAccessLoan(a,char,permission)
    if a.borrower=='character:'..char then return true end
    local job=a.borrower:match('^business:(.+)') or a.borrower:match('^government:(.+)')
    if not job or not B.jobLoanRights(char,job)[permission] then return false end
    local linked=F.account(a.repayment)
    if not linked or linked.account_type=='loan' then return false end
    local rights=F.rights(linked,char,a.status=='paid')
    return rights.ViewLoans and rights[permission]==true
end

function B.decorateLoan(account,char)
    local a=B.readLoan(account.account_number)
    if a.status=='paid' or not account.permissions.ViewLoans then return false end
    local t=a.terms
    local due=t.Schedule[t.Index]
    local total=B.settlement(a)
    local linked=F.account(a.repayment)
    local p=account.permissions
    p.ManageAccount=p.ManageAccount and p.ManageLoans and B.policy.AllowAccountRenaming
    account.physical=false
    account.formatted='−'..F.format(a.currency,total)
    account.loan={id=a.id,status=a.status,product=a.product,lender=(B.policy.Banks[a.lender] or {}).Name or a.lender,
        principal=a.principal,outstanding=a.outstanding,interest=total-a.outstanding,settlement=total,
        next_due=a.next_due,nextAmount=math.min(a.outstanding,due.Principal)+a.accrued+B.accrual(a,a.next_due),
        rate=t.AnnualInterestRate,repayment=a.repayment,repaymentLabel=linked.label,
        reserve=t.Reserve,canChange=p.ManageLoans and settings().AllowChangeRepaymentAccount~=false,
        canPay=p.RepayLoans and settings().AllowAdditionalRepayments~=false}
    return true
end

function B.setRepayment(char,a,id)
    check(settings().AllowChangeRepaymentAccount~=false and a.status~='paid','DENIED')
    check(B.canAccessLoan(a,char,'ManageLoans'),'DENIED')
    local replacement=B.account(id,a.currency,a.borrower)
    local rights=F.rights(replacement,char)
    check(rights.ManageLoans and rights.Transfer and id~=a.terms.Reserve,'DENIED')
    S.commit({q('UPDATE ewe_bank_loans SET repayment=? WHERE id=?',id,a.id),
        q('INSERT INTO ewe_loan_account_changes(loan_id,actor,previous_account,new_account) VALUES(?,?,?,?)',
            a.id,char,a.repayment,id)})
    return true
end
S.actorExport('SetLoanRepaymentAccount',function(_,src,loanId,id)
    return B.setRepayment(S.char(src),B.readLoan(loanId),id)
end)

-- All sources are checked under the same writer lock as the repayment.
function B.paymentSource(a,id,char,external)
    local source=B.account(id,a.currency)
    local self=source.owner_type..':'..source.owner_id==a.borrower
    check(id~=a.terms.Reserve,'DENIED')
    if not self then
        check(external and settings().AllowThirdPartyRepayments==true and source.owner_type=='character','DENIED')
    end
    if char then
        local rights=F.rights(source,char)
        check(rights.Transfer and (not self or (rights.RepayLoans and B.canAccessLoan(a,char,'RepayLoans'))),'DENIED')
    end
    return source,self
end

function B.transferToLoan(provider,source,target,value,data,char)
    check(target.status=='active' and source and source.currency==target.currency,'CURRENCY_MISMATCH')
    check(settings().AllowAdditionalRepayments~=false and B.policy.Currencies[source.currency].Transfer~=false
        and B.policy.Currencies[source.currency].Transferable~=false,'NOT_TRANSFERABLE')
    local a=B.readLoan(target.account_number)
    local _,own=B.paymentSource(a,source.id,char,true)
    if type(data)=='string' then data={Description=data} end
    local ref=data.Reference or MySQL.scalar.await('SELECT UUID()')
    local result=B.repay(a,tonumber(value),ref,false,source.id,char or data.Actor,data.Description,provider)
    if own then return result end
    return {Amount=result.Amount,Reference=ref}
end
