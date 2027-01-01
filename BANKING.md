# Banking and lending

## Deployment

Back up the database before deploying the updated resources together. Start oxmysql,
ewe-core, ewe-inventory, ewe-ui and ewe-banking.

Core creates the tables in `sql/services.sql`. The interface publishes settings
from `ewe-banking/config.lua`. Account numbers are permanent. Mask changes apply
to future accounts. Core locks the domestic currency at first registration.

Wait for `exports['ewe-core']:BankingReady()` before using bank services. A fresh
database needs one successful policy registration. After that, the core restores
the saved policy on its own, including after a cold restart. Restarting the teller
interface publishes configuration changes. Core owns character account setup,
money, inventory transactions, jobs, loan and credit exports and both schedulers.
No dealership or phone resource needs a running teller interface.

Use one core writer per database. The inventory provider must be available for
cash. Scheduled payments use wall-clock time and process offline characters.
After downtime the scheduler handles one overdue period per account or loan
per minute. In-memory quotes expire on core restart. Accepted loans persist.

## Configuration

- The stock domestic currency is NZD. Only a character's own domestic personal
  or savings account can be their default. Use explicit account IDs for other
  currencies. Add a code to Config.Currencies, optionally define a unique Cash
  item in ewe-inventory and configure interest and loan exposure separately.
  Cash.Value uses minor units per item. Omit Cash for digital accounts.
  Keep existing codes and precision. Use Open=false to retire new foreign accounts.
  Deposit, Withdraw and Transfer flags can suspend specific bank actions.
  Crypto remains under its registering provider.
- Set `Loans=true` on a currency and supply its weight in `Config.Lending.ExposurePercent` to allow new loans. NZD is enabled and USD is disabled. To enable AUD, uncomment its currency entry and add an AUD exposure weight appropriate to your economy. Disabling new loans removes the currency from offers and blocks new quotes and issuance. Keep its weight while loans remain outstanding so repayments and borrowing limits continue to work.
- A mask such as `##-####-#######-###` uses bank, branch, holder and suffix.
  `07-1890-#######-###` fixes the prefix. The final ten positions must be
  placeholders. A joint account has its own holder identity. The creator can
  invite co-owners or limited members. All owners must approve a zero-balance
  closure. An owner can leave when another owner remains.
- Account numbers are strings. Resolve them with `core:ResolveBankNumber(number)`
  and retrieve them with `core:GetBankAccountNumber(id)`. Transfers require
  active accounts in the same currency. Saved payee labels are private nicknames.
- Register government jobs with Type='government' or set BankOwnerType='government'
  on a department's job definition. Set BusinessAccounts={'Operating','Payroll'}
  to provision accounts. Register job providers in ewe-core/config/jobs.lua.
  The job name is the permanent organisation ID. ManageFunds grants full access.
  Otherwise define BankViewBalance, BankViewTransactions, BankDeposit,
  BankWithdraw, BankTransfer, BankManageAccount, BankCreateAccount, BankCloseAccount,
  BankManagePermissions, BankViewLoans, BankApplyLoans, BankRepayLoans and
  BankManageLoans as needed. Employee restrictions can
  reduce the permissions of a role on a particular account. Payroll is protected.
- Set `Config.Interaction` in `ewe-banking/config.lua` to `ewe-core` for native prompts (default), `ox_target` or `gem_interaction`. Only the selected provider registers teller and ATM interactions. If it is unavailable, banking waits for it to start.
- Targeting uses Config.ATMModels. Networked ATMs are verified by entity, model,
  routing bucket and range. Static map props require registered positions in
  Config.Locations or shared/atms.lua. QuickAmounts use major units. ATM limits
  are minor units per currency, with daily limits per character and database day.
- Savings earn time-weighted interest for completed UTC days. Rate is in annual
  basis points. Minimum and Maximum apply to balances throughout the day.
  Set Interest.NZD.Source to a treasury account ID to fund payments. Without a
  source the system issues interest. Unfunded transfers retry.
- Lending uses equal principal instalments and simple interest on outstanding
  principal over actual elapsed seconds up to the due date, with a 365-day year.
  Extra payments reduce future interest. The schedule is the original estimate.
  No late interest is charged beyond the current due date. After the grace
  period a missed payment affects credit. Default stops automatic collection.
  Manual settlement remains available. Credit gains have rolling 24-hour and
  30-day limits. The initial score is 650.
- Set Banks.fleeca.Reserves={NZD=123} for reserve lending. The reserve funds
  issuance and receives repayments including interest. With no reserve, issuance
  creates funds and repayment removes them. ExposurePercent scales outstanding
  loans into domestic minor units for borrowing limits only. Tune the supplied
  game weights, rate tiers, product limits, optional MaxInstalment and cooldowns
  before launch. No currency exchange or salary-based underwriting is performed.

## Server integrations

All examples use `local core=exports['ewe-core']`. Loan and credit calls take one
table and return `true, result` or `false, reason`. Only call them from trusted
server code. Validate the sale, price, party identities and eligibility on the
server. Never forward an arbitrary client payload. Use integer minor units.
There is no loan resource whitelist.

### Award credit without a loan

```lua
local ok, result = core:RecordCreditEvent({
    CharacterId=characterId, Event='property_purchase_full',
    Amount=pricePaid, Reference='house-'..saleId
})
```

Call once after a completed purchase. The configured minimum applies to Amount.
The same resource can call ReverseCreditEvent with the same CharacterId and
Reference on refund. AddCreditScore and RemoveCreditScore accept CharacterId,
positive Amount in points, Reason and Reference. GetCreditScore, GetCreditRating
and GetCreditHistory accept CharacterId. Substitute Subject={Type='business',
Id='luxuryautos'} for a separate business profile. References are scoped to
subject and originating resource. History returns the latest 50 changes.

### Dealer finance

```lua
local request = {
    Borrower={Type='character', Id=characterId},
    Merchant={Type='business', Id=dealershipJobName},
    Product='vehicle', Currency='NZD', Lender='fleeca',
    PurchasePrice=1500000, Deposit=300000, TermDays=60,
    RepaymentAccount=playerAccount, DestinationAccount=dealerAccount
}
local ok, eligibility = core:CheckLoanEligibility(request)
if not ok then return false, eligibility end
local quoted, terms = core:GetLoanQuote(request)
if not quoted then return false, terms end
```

Show the borrower the deposit, lender, merchant, repayment account, rate,
TotalRepayable and Schedule. Associate terms.Id with a server-side pending sale.
On explicit acceptance the borrower's client sends
`TriggerServerEvent('ewe:banking:acceptQuote', terms.Id)`. Listen on the server
for `ewe:banking:quoteAccepted`. Check the event's QuoteId and Source against the
pending sale and current character. Only the quoting resource can issue it.

```lua
local ok, agreement = core:CreateLoan({
    QuoteId=terms.Id, RepaymentAccount=playerAccount,
    DepositAccount=playerAccount, DestinationAccount=dealerAccount,
    Reference='vehicle-'..saleId, Metadata={VehicleId=vehicleId}
})
```

Use a unique reference across all dealerships managed by the same resource.
The server rechecks exposure across lenders and merchants and verifies that
the destination belongs to this dealership. The deposit, loan proceeds, both
ledger histories and the loan record commit together. The dealership receives
the full price. The borrower owes the lender. Deliver the vehicle once after
success. Asset delivery belongs to the selling resource. Recover interrupted
sales with GetLoanByReference({Reference=...}) from that resource, using the
stored metadata to resume delivery. A closed merchant does not cancel debt.

GetLoanProducts lists products. GetLoanOffers compares banks without producing
a consumable quote. GetBorrowingCapacity uses the eligibility request. Direct
personal or business loans take Principal instead of PurchasePrice and Merchant.
Organisation borrowers use their job ID and require authorised staff acceptance.

GetLoan, GetLoanBalance, GetLoanPayments, GetSettlementQuote and
GetRepaymentSchedule take {Id=loanId}. GetBorrowerLoans takes Borrower and
GetMerchantLoans takes Merchant. MakeLoanRepayment takes Id, Amount and a
unique Reference. SettleLoan takes Id and Reference. Both default to the linked
repayment account and accept an optional SourceAccount for a single payment. Loan balances are outstanding principal. Settlement includes
accrued interest.

Server events use the `ewe:banking:` prefix. loanCreated, loanOverdue,
loanDefaulted and loanSettled carry the agreement including Id, Merchant,
OriginResource and Metadata. loanPayment includes Id, Amount, Outstanding and
Status. creditChanged includes Subject, Points, Score, Reason and Reference.
Any repossession or property transfer belongs to the originating resource.

## Loan accounts

Core assigns a permanent loan account number in the issuance transaction.
CreateLoan returns LoanAccountId, LoanAccountNumber and
RepaymentAccount alongside the agreement Id.

The Loans section shows the settlement amount as a negative balance. Principal
and accrued interest live on the agreement. The numbered account has no spendable
funds and cannot be used for cash, outgoing transfers, default selection or manual
closure. Active, overdue and defaulted loans protect their linked payment accounts
from closure. Settlement closes the loan account automatically, retires the number
and keeps the agreement under Services. Other outstanding links still prevent
closure of the funding account.

At a branch, select a loan to see its activity, schedule and linked account.
Use Make payment, Settle loan or Transfer to its public number. Payments cover
interest first. Extra principal can shorten the schedule. Overpayments are
rejected, and once due, a payment must cover the instalment. One-off payments
leave automatic collection unchanged. Manage loan lets the borrower change the
linked account independently. Eligible sources are active personal, savings or
organisation accounts of the same borrower and currency, excluding the reserve.
Joint accounts are excluded.

Organisation staff need BankViewLoans to inspect loans. BankApplyLoans,
BankRepayLoans and BankManageLoans each imply visibility. Payments require
BankRepayLoans and transfer access to the funding account. Changing the linked
account requires BankManageLoans on both accounts and transfer access on the
replacement. ManageFunds grants all of these rights.

Configure Config.Lending.Accounts in ewe-banking. ShowInSidebar controls the
loan section and ShowAtATM enables read-only ATM balances. AllowRenaming,
AllowAdditionalRepayments and AllowChangeRepaymentAccount control branch
actions. AllowThirdPartyRepayments defaults to false. Enabling it permits
transfers from another borrower's personal or savings account by number.

Server resources can call these ewe-core exports with internal IDs.

- GetLoanAccount(loanId) returns the account with its public number.
- GetLoanByAccount(accountId) returns the agreement. IsLoanAccount(accountId)
  checks the account type, including closed loan accounts.
- GetLinkedLoans(accountId) lists unpaid agreements using that account.
- SetLoanRepaymentAccount(src, loanId, accountId) and CanCloseAccount(src, accountId)
  check the acting character and return a success flag and result or error.
  CloseAccount always checks again.
- BankPayment with the Transfer action and TransferMoney route loan destinations
  through repayment. GetLoanPayments includes the source account, actor, automatic
  flag and remaining principal.

### Loan interest activity

Config.Lending.InterestPosting.IntervalHours defaults to 24 real hours from
issuance. PostOnRepayment and PostOnSettlement default to true. A payment
splits the calculation period at the point the principal changes. Disabling
the corresponding setting leaves a partial period marked accrued until the next
posting boundary. Interest through the instalment due date is always recorded.

Core records charges in ewe_loan_interest. These entries explain the existing
settlement amount and never debit the borrower a second time. The calculation
uses outstanding principal, the agreement rate and elapsed seconds on a 365-day
basis. It preserves fractional cents and the existing cap at the next due date.
The scheduler catches up missed intervals. Completed periods can be rebuilt
from payment receipts when the reconstructed totals match the agreement.

GetLoanInterest({Id=loanId}) returns newest-first charges in minor units with
period_start, period_end, principal, rate (basis points), amount, posted_at
and pending. A live partial interval has no posted_at until recorded. Pending
interest is already included in the settlement quote. In the branch, use the
Interest filter and select a charge for details. Settled loans retain their
interest history in Services.

## Branch services

Select Services at a branch to view the credit report, review loan eligibility,
browse loan history, manage personal recipients or respond to joint account
invitations. Accounts returns to the selected bank account. ATMs do not offer
Services. The profile selector lists organisations with loan viewing rights.
Recipients and invitations always belong to the current character.

The report shows the configured rating thresholds and 30-day score change.
Capacity is indicative for each product and currency at the selected branch.
The lender checks the application again on quotation and issuance. Dealership
and property finance remain merchant-originated. Each currency has separate
borrowing, interest paid and outstanding totals. Unpaid loans include accrued
interest in the amount owing. Historical totals cover all visible agreements
regardless of search filters.

Trusted server exports return a success flag followed by the result or error.
Pass CharacterId or Subject={Type='business',Id=jobName} for borrower reports.
Government subjects use Type='government'. Monetary values use minor units.

- GetCreditReport accepts an optional Lender. It returns score, rating, tiers,
  change, guidance, eligibility offers and the first page of loans.
- GetCreditTimeline takes Days (7, 30, 90 or 0 for all time) and zero-based Page.
  It returns up to 12 events, a more flag, an opening score and daily closing
  scores grouped by UTC day. The activity list retains individual adjustments.
- GetLoanHistory takes zero-based Page, Search, Status, Product, Lender (display
  name), Currency, From and To. Opening dates use Unix seconds, inclusive From
  and exclusive To. Pages contain up to 12 records.
- GetLoanSummary returns totals keyed by currency.
- GetLoanAgreement and GetLoanStatement take {Id=loanId}. Statements include
  terms, payment and interest records, remaining schedule and settlement totals.

These exports are for trusted resources. Player-facing requests must authorise
access. The branch uses BankLoanRequest with the current player source. Loan
history checks organisation rights and repayment account restrictions, including
after settlement or closure of the repayment account.

Loan agreements store the lender name, applicable merchant name and original
repayment account number at issuance. Core records the settlement time at payoff.

## Banking workload check

Run `python -B ewe-core/tests/banking_load.py` from the EWE directory with
EWE_TEST_PORT set to a disposable local MariaDB instance whose data directory
contains ewe_banking_test_db. The fixture creates a separate database per run.

The script creates 120 borrowers with one personal account and one active loan
each. It measures sequential branch opens with a statement, credit reports,
timelines and core transfer calls. It also measures scheduler passes with
nothing due, daily interest, scheduled repayments and a week of catch-up.
The SQL count includes executed statements and excludes transaction control.
The totals include local database waits. The fixture stubs FiveM waits, network
events and inventory. Use staging with concurrent clients to measure live queue
delays, server frame time and the effect of other resources.

Within Services, personal report data can be reused for up to 15 seconds.
Refresh, returning to Accounts and switching profiles invalidate or replace it.
Organisation reports, quotes and financial writes always require a server call.

## Service concurrency and monitoring

The gate in server/services.lua is local to one FXServer process. Run a single
economy writer against a database. Up to eight ordinary bank transfers, direct
account credits/debits and read-only reports can proceed concurrently. A write
reserves all affected accounts before reading balances. Requests touching a
busy account retain their order. An exclusive request blocks later admissions
until it completes. Loan destinations restart under exclusive access before
any write because repayment may also change a reserve, a credit score and the
loan agreement. Inventory, payroll and account management remain exclusive.

Loan interest postings run in batches of up to 16 agreements. Each batch
rechecks current agreements under the gate and groups at most 64 postings
per insert. Automatic collections remain separate transactions with a yield
between borrowers. The payment and its interest postings commit together.
If collection fails for insufficient funds or a locked account, interest is
recorded independently before checking arrears.

Call `exports['ewe-core']:GetServiceMetrics()` from a server resource. The
snapshot covers all core services using the gate since startup.

- running, queued, peak, maxQueue and parallelism describe admission pressure.
- started counts admitted attempts, including retries. timeouts counts waits
  exceeding eight seconds. maxWaitMs measures admission latency.
- slow counts calls taking at least 250 ms after admission. maxRunMs includes
  time awaiting the database. slowCommits and maxCommitMs measure transactions
  through Services.commit against a 100 ms threshold.
- interestLastMs, interestMaxMs, loansLastMs and loansMaxMs measure whole
  scheduler passes including yields. They are elapsed times, not CPU times.

Run `python -B ewe-core/tests/banking_concurrency.py` using the same disposable
database settings as the workload check. The simulation interleaves operations
at database waits and tests contention, session changes, timeouts and competing
settlements. Measure actual frame times and queue pressure on staging before
changing the concurrency limit.
