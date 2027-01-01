# Employment and finance

## Installation

Use a coordinated server restart. Back up the database first. The initial core
startup creates tables from `sql/schema.sql` and `sql/services.sql`. Use the
employment exports below to read jobs and roles. Unknown jobs and roles grant no access.
The character picker shows playtime only. Admin privileges are separate.

Start oxmysql, ewe-ui and ewe-core before the resources that use them. Keep
your existing character and other framework resources. If starting the whole
[ewe] group, avoid starting individual resources a second time. Otherwise the
new resources can be added individually.

```cfg
ensure ewe-inventory
ensure ewe-hud
ensure ewe-banking
ensure ewe-businesses
ensure ewe-payroll
ensure ewe-crypto
ensure ewe-police
ensure ewe-ambulance
ensure ewe-mechanic
```

The core works without the above providers. Wait for `ServicesReady()` before
registering persistent definitions. All examples use **server** exports unless
marked client. Writes return `true, result` or `false, reason`. Queries return
their values directly. The ID passed as actor is the online player server ID.
Permanent employees and account members use **character IDs**. Account IDs in
the bank are financial account IDs. Never forward a client-supplied actor ID.

## Citizen IDs

Set `Config.CitizenID` in `ewe-core/config/main.lua`. The default `AAA#####` generates three uppercase letters and five digits, such as `EKT33532`. Each `A` draws from `Letters` and each `#` draws from `Numbers`. Other characters are fixed and letters are uppercased. Use up to 64 printable ASCII characters without spaces and at least one placeholder. The default alphabet skips I and O. Include I to allow IDs like `EKI33532`, or use `EKI#####` for a fixed EKI prefix.

Core assigns a unique ID when creating each character. IDs stay reserved after soft deletion and format changes apply only to newly assigned IDs. Keep enough combinations available for the character population.

Server resources can call the following exports on `ewe-core`.

- `GetCitizenID(source)` returns the ready player's Citizen ID.
- `GetCitizenIDByCharacterID(id)` returns the cached Citizen ID for an internal numeric key, including deleted records.
- `GetCharacterByCitizenID(value)` resolves a case-insensitive public ID to `{id, citizenId, identity}` for online or offline characters. Deleted characters are excluded.

Missing lookups return nil. Check permissions separately before acting on a lookup. Use account numbers for bank transfers.

## First session

1. Spawn a character. Open `/jobs` or visit a bank teller to find your Citizen ID.
2. On the server console, try the following with internal numeric character IDs from the admin menu. The first
   command assigns a configured job. The second creates a business with an
   owner, operating account and payroll account in one transaction.

```text
ewe_hire 125 police chief
ewe_business hound_auto 125 Hound Automotive
```

3. In `/jobs`, select the job, clock in, choose the primary job, hire by Citizen
   ID, manage employees or resign. Clock out before switching shifts. An owner
   role marked Protected cannot be assigned, edited or resigned through the
   employee menu. Business owners can add roles and set pay by role.
4. At a bank teller, copy the account number for transfers. Open
   savings and joint accounts, rename accounts, change the default, inspect
   statements, manage joint members and close empty non-default accounts.
   Values entered in the UI are major units. Deposit cash at a branch and
   withdraw cash at a branch or ATM. Both require a validated location in bucket 0.
   ATMs only support checking balances and withdrawing cash.
   Use gem_interaction or ox_target to select **Use ATM** or **Speak to bank teller**.
   Banking closes when you leave the interaction range.
   For static map objects, add machines to Config.Locations in ewe-banking/config.lua
   and add any custom prop names to Config.ATMModels. Remove displaced stock
   locations from ewe-banking/shared/atms.lua. Config.ATMBlips controls map pins.
5. `/wallet BTC` or `/wallet ETH` provides a separate in-game wallet outside banking.
   Each wallet uses a single currency. Transfers require matching currencies.
   There is no external wallet connection or market-price feed.
6. Salaries in job configs are disabled by default. Enable the desired roles or
   set a business salary in /jobs. Fund the Payroll account before payday.
   The default starting balance is zero. Set Config.StartingBalance in ewe-banking/config.lua in minor units
   before rollout if desired. A positive value pays existing and new characters
   on their next spawn if they have never received the starting payment.

The starter job resources provide sample police lockers, `/treat <server ID>`
for nearby patients and `/servicecar` for the mechanic driving a vehicle.
Lockers require ewe-inventory. Configure their positions for the station interior.
Additional rights such as Arrest are available to your own gameplay scripts.

## Job providers

Allow a resource and its types in Config.Employment.Providers. Each provider
owns its definitions. Static jobs come from resource configuration. Dynamic
jobs store their editable roles in the database. A stopped provider loses
effective job access. A dynamic provider calls ActivateJobs on restart and a
static provider registers its definitions again. Removing a definition leaves
the employee data intact. A second provider cannot claim its name.

```lua
local core = exports['ewe-core']
CreateThread(function()
    while not core:ServicesReady() do Wait(100) end
    assert(core:RegisterJobType('courier', {Title='Courier'}))
    assert(core:RegisterJob('express', {
        Title='Express Delivery', Type='courier',
        Duty={Enabled=true, Default=false},
        Permissions={Dispatch={Title='Dispatch orders',RequireDuty=true}},
        Roles={
            supervisor={Title='Supervisor',Rank=10,Permissions={
                Dispatch=true, Hire=true, Fire=true, ViewEmployees=true}},
            driver={Title='Driver',Rank=20,Permissions={Dispatch=true}},
        },
    }))
    core:RegisterCommand('dispatch', {
        help='Show dispatch orders',
        Job={Name='express',Permission='Dispatch',RequireDuty=true},
    }, function(src)
        -- Fetch this driver's orders on the server.
    end)
end)
```

Lower numbers outrank higher numbers. Equal ranks are peers. Hierarchy switches
in Config.Employment or job.HierarchyPermissions let holders of the relevant
permission act on peers and higher ranks. Self-management of access stays blocked.
A grant requires the acting employee to hold that permission, including any duty
requirement. Unknown rights have no effect until defined. Standard rights are
Hire, Fire, Promote, Demote, ManageRoles, ManagePermissions, ManageSalaries,
ManageFunds, ViewEmployees, ManageDuty and ViewLogs.

| Server exports | Use |
| --- | --- |
| RegisterJobType(name,data), RegisterJob(name,data), RegisterJobs(map), RegisterJobPermissions(name,map) | Define static jobs and custom rights |
| CreateJob(data,founderCharacterId,role), UpdateJob(name,patch), ArchiveJob(name), ActivateJobs() | Dynamic provider operations. Archive requires no employees |
| GetJobTypes(), GetRegisteredJobs(), GetJobDefinition(name), JobExists(name) | Definitions and availability |
| GetPlayerJobs(src), GetCharacterJobs(id), GetPrimaryJob(src), SetPrimaryJob(src,name) | Membership and primary job |
| GetEmployees(name), GetEmployee(name,id), HasJob(src,name), HasJobType(src,type) | Roster and active employment |
| HireEmployee(src,id,name,role), FireEmployee(src,id,name,reason), SetEmployeeRole(src,id,name,role) | Online manager and online or offline employee. Only the registered provider may use actor 0 to hire through the export |
| SuspendEmployee(src,id,name,enabled), SetEmployeePermissions(src,id,name,patch) | Pass true, false or 'inherit' per override |
| CreateJobRole(src,name,key,data), UpdateJobRole(src,name,key,data), DeleteJobRole(src,name,key) | Dynamic roles. Send Title, Rank and Permissions |
| SetJobSalary(src,name,role,minorUnits,minutes) | Business-funded role salary. Pass false for the amount to disable |
| GetJobRoles(name), GetJobRole(src,name), GetJobRank(src,name) | Read the role map, role key or rank |
| HasJobPermission(src,name,key), GetJobPermissions(src,name) | Effective job permissions |
| CanManageEmployee(src,id,name,action), CanAssignJobRole(src,name,role,action) | Check a specific management operation |
| SetDuty(src,name,enabled,optionalTargetId), IsOnDuty(src,name) | Shift status |
| GetDutyPlayers(name), GetDutyPlayersByType(type), GetDutyCount(name), GetDutyCountByType(type) | Online players, counted once per query |

For business creation from a purchase resource, allow its name in
`ewe-businesses/config.lua` under Creators. Call
`exports['ewe-businesses']:CreateBusiness('shop_42','My Shop',characterId)`
from the server. The stable job key is also the business owner ID for bank
accounts. ManageFunds includes all business banking rights. For limited access,
grant BankViewBalance and the required BankDeposit, BankWithdraw, BankTransfer,
BankViewTransactions or BankManageAccount rights. Access follows employment.

Use `ewe:jobs:changed` with job name and optional character ID to invalidate
cached views. Named events such as `ewe:jobs:hired`, `ewe:jobs:fired`,
`ewe:jobs:roleChanged`, `ewe:jobs:permissionsChanged` and
`ewe:jobs:dutyChanged` receive a table with job, characterId and actor. Read
the current values again before performing a protected action.

## Money providers

[Banking and lending](BANKING.md) covers rollout, configuration, dealer finance, credit
events and scheduled payments. Configure the default currency (NZD), physical
items, bank branches and lending policy in ewe-banking/config.lua. The first
successful registration persists these settings. Core restores the policy on
startup and keeps running when the branch interface stops. Call BankingReady()
to check availability. The general ServicesReady() check covers database startup.

Only domestic personal and savings accounts can become the default. All foreign
payments require explicit accounts. Wallets registered by ewe-crypto remain
available through general ledger exports and stay separate from banking.

All installed server resources can call the finance exports without configuration.
Direct credits, debits and transfers are privileged operations. Use BankPayment
for player-authorised payments. Currency and job providers retain ownership
of their definitions, crypto wallet creation and business account creation.
The calling resource identifies the transaction provider for logging and duplicate checks.
Do not expose these exports directly as network events. The database is the
balance authority. Use one running core per economy and route all writes
through it. The service queue serialises conflicting changes within that
server process. Independent transfers can run concurrently. Cash, payroll,
account administration and loan changes take exclusive access.

Amounts use positive **integer minor units** or canonical integer strings,
up to 60 digits. Balance reads return strings. Use ParseMoney and FormatMoney
instead of floating point. For example, 50000 represents $500.00. Registered
precision cannot be changed in place. Use a unique stable Reference per logical
payment. Repeated references from the same provider return DUPLICATE.

```lua
local core = exports['ewe-core']
-- Register a currency from a server resource
assert(core:RegisterCurrency('CHIPS', {
    Title='Casino chips',Symbol='chips',Decimals=0,
    SymbolPosition='after',Transferable=false,
}))

-- A server-side shop
local ok, receipt = core:RemoveMoney(src,'bank',50000,{
    Reference='repair-'..invoiceId, Description='Vehicle repair'
})
if not ok then return false,receipt end
```

| Server exports | Use |
| --- | --- |
| GetDefaultCurrency(), GetCurrencies(), GetCurrency(code), CurrencyExists(code), ParseMoney(code,text), FormatMoney(code,minorUnits) | Currency queries and exact display |
| RegisterCurrency(code,data), RegisterAccountType(name,data), GetAccountTypes() | Only the registering resource can update its definitions. Currency precision is fixed. |
| RegisterPhysicalCurrency(code,{Item='cash',Value=100}) | Currency provider maps one inventory item to a positive number of minor units. |
| RegisterBankingProvider(policy) | Publish the full policy from ewe-banking. |
| EnsureDefaultAccount(src) | Core creates or finds the character's default account and applies any unpaid starting funds. Returns true and the account ID on success. |
| GetMoney(src,kind,code), HasMoney(src,kind,amount,code) | Use bank or cash. Currency is optional |
| AddMoney(src,kind,amount,details,code), RemoveMoney(src,kind,amount,details,code) | Use a description or a details table |
| CreateAccount(data), GetAccount(id), GetAccounts(ownerType,ownerId), GetAccountBalance(id) | Create with Name, Currency, Type and Owner={Type=...,Id=...} |
| GetAccessibleAccounts(src), GetDefaultAccount(characterId,code), SetDefaultAccount(src,id) | Account discovery and default selection |
| OpenBankAccount(src,type,label,currency,bank,branch,job), RenameAccount(src,id,label), CloseAccount(src,id), FreezeAccount(id,reason) | Pass false as the freeze reason to unfreeze |
| ShareBankAccount(src,id,characterId,rights), AnswerBankInvite(src,id,accept), LeaveJointAccount(src,id) | Joint accounts. DailyWithdrawal and DailyTransfer are separate minor-unit limits per database calendar day |
| GetAccountMembers(id), HasAccountPermission(id,characterId,key) | Read shared rights |
| BankPayment(src,action,id,target,amount,reference,description,atm) | Transfer, Deposit or Withdraw. Check physical proximity in the calling banking resource |
| CreditAccount(id,amount,details), DebitAccount(id,amount,details), TransferMoney(fromId,toId,amount,details) | Trusted transactions, including offline recipients |
| GetTransactions(id,page), GetTransaction(transactionId) | Pages of 25 entries, starting at zero. Use a compensating transfer for corrections |
| PaySalary(job,characterId,periodStart) | Reserved for the payroll provider |

The server events `ewe:money:balanceChanged` and `ewe:money:transaction` fire
after successful commits. Personal account notifications can be disabled in
ewe-hud/config.lua. The client exports `exports['ewe-banking']:OpenBank()`
and `exports['ewe-businesses']:OpenJobs()` open the themed interfaces.
OpenBank requires a nearby ATM or branch and applies that location's restrictions.

Physical currency is counted in pockets. The stock cash and cash_usd items represent 100 minor units of NZD and USD respectively.
Cash stored elsewhere stays in its inventory until moved to pockets. An alternate
inventory provider must implement GetItemCount and CommitCash(src,characterId,
item,delta,queries,transactionId). Only accept this operation from ewe-core.
Include the supplied SQL in the same transaction as the inventory write and
publish cached state only after commit.

Payroll tracks continuous online time in memory. Shift progress resets on
resource restart, logout or employment changes. Completed payments persist.
System funding creates currency. Business and government salaries debit the
configured PayrollAccount belonging to the job, or the business Payroll account.
Custom funding sends the server event ewe:payroll:custom(job,characterId,
periodStart,salary). The custom handler owns payment and deduplication.
