# The Forge link for Marketwright

Marketwright in game keeps only the latest of everything. These scripts keep all of it on the Forge and send back what
weeks of it say. The data format is in `../docs/forge-link.md`. Python 3, nothing to install.

| Script | Runs on | What it does |
|---|---|---|
| `gamepc.py` | the gaming PC | When the game saves `Marketwright.lua` (every /reload and logout), sends a copy to the Forge. Puts the brain the Forge sends back into `Interface\AddOns\MarketwrightBrain`. On its first run it puts in a starter brain, which turns recording on. It only ever reads the saved file. |
| `forge.py` | the Forge | Takes each copy from Downloads, keeps it (gzipped, in `raw\`), reads it into `archive.sqlite`, works out sales, takedowns and re-ups, and sends the brain back. |
| `remote.py` | the gaming PC | Sends the Forge new code and job requests, signed, and reads its replies. |
| `store.py`, `analyze.py`, `brain.py`, `luasv.py`, `pack.py`, `link.py`, `signing.py`, `backtest.py` | | The archive, the rules (written out at the top of `analyze.py`), the brain file, the saved-file reader, Marketwright's packing, sending, signing, and the back test. |

Files go between the two machines with Taildrop (`tailscale file cp`). On Windows a file you're sent lands in your
Downloads folder. "Send Files" has to be on in the Tailscale admin console. It already worked from the gaming PC
to the Forge on 5 Dec 2026.

## Set up once

**On the Forge**, in PowerShell (the data folder can be anywhere; this one is next to the other Forge data):

```powershell
$py = "C:\Users\ajish\AppData\Local\Programs\Python\Python312\pythonw.exe"
$forge = "<the folder you cloned to>\craftwright-marketwright\forge"
$a = New-ScheduledTaskAction -Execute $py -Argument "`"$forge\forge.py`" --inbox C:\Users\ajish\Downloads --data C:\Users\ajish\Marketwright-Forge --send-to desktop-8ea9hst" -WorkingDirectory $forge
Register-ScheduledTask -TaskName "Marketwright Forge" -Action $a -Trigger (New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME")
Start-ScheduledTask -TaskName "Marketwright Forge"
```

**On the gaming PC**:

```powershell
$py = "C:\Users\AJ\AppData\Local\Programs\Python\Python312\pythonw.exe"
$forge = "C:\Users\AJ\source\repos\SATC\craftwright-marketwright\forge"
$a = New-ScheduledTaskAction -Execute $py -Argument "`"$forge\gamepc.py`" --wow `"C:\Program Files (x86)\World of Warcraft\_forever_`" --account CARBONAE --forge satc-forge" -WorkingDirectory $forge
Register-ScheduledTask -TaskName "Marketwright to Forge" -Action $a -Trigger (New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME")
Start-ScheduledTask -TaskName "Marketwright to Forge"
```

Then `/reload` in game. The starter brain loads and recording starts. From then on, every /reload sends what was
recorded, and the next /reload after the Forge answers loads its brain.

PowerShell's `Register-ScheduledTask` is used rather than `schtasks /TR`, whose command is cut off at 261
characters (these are longer). The trigger names your own Windows account: a logon trigger for any user needs an
administrator PowerShell, and without `-User` that is what you get ("Access is denied").

## Another gaming PC

Build the package on the owner's PC, from what is committed:

```powershell
python guild-addons\setup\make_setup.py --out MarketwrightSetup.zip
```

On the other PC, unzip it and double-click `Setup.bat`. It installs Python and Tailscale if they're missing (Windows
asks first), waits while you sign in to Tailscale, then puts in every guild add-on, the Forge link and the starter
brain, and registers "Marketwright to Forge" for every WoW account on that PC (`guild-addons/setup/setup_gamepc.py`
says each step). Then log in to WoW and /reload once. Running it again updates everything.

That PC's copies are named for it (`Marketwright-<account>~<pc>-<time>.lua`), and the Forge sends each PC its own
brain: the same prices, from every PC, but a receipt only for that PC's own saved file. One account played on two
PCs has two saved files, each with its own outbox. A copy with no PC in its name goes to `--send-to`, as before.

## Checking on it

- Gaming PC log: `%TEMP%\marketwright-gamepc.log` (each copy sent, each brain installed).
- Forge log: `C:\Users\ajish\Marketwright-Forge\forge.log` (each file read, how many new batches, each brain sent).
- Try either by hand once: add `--once` to the command.

## Sending the Forge code and jobs

Nobody has to sit at the Forge. From the gaming PC:

```powershell
python remote.py update                     # this folder's code goes to the Forge, which switches to it
python remote.py ask status                 # its log, its archive's counts, which code it runs
python remote.py ask backtest --names The   # backtest.py, on the Forge's archive
python remote.py ask rebuild                # the archive made again from every file kept
python remote.py ask market                 # every item's sales a day, usual price and listed (export.py)
python remote.py replies                    # what came back (the Forge looks every 30 seconds)
```

Both ends hold the same key: `%USERPROFILE%\.marketwright-forge\key` here, `<data>\forge.key` on the Forge. It is
never in the repository. The Forge takes only what is signed with it, only jobs on its fixed list (`signing.JOBS`),
and only something newer than the last it took, so a file sent twice does nothing. Anything else is logged and moved
to `<data>\refused`. Before new code goes in, the old is copied to `<data>\code-backup\<time>`; to go back, copy
that folder over `code\forge` and run `python remote.py ask status` to check.

**Once, by hand.** The first time, the Forge needs the key and the code that knows about it. `python remote.py key`
makes the key here; send it and an update with `tailscale file cp`, then on the Forge in PowerShell:

```powershell
Stop-ScheduledTask -TaskName "Marketwright Forge"
$dl = "$env:USERPROFILE\Downloads"; $home2 = "$env:USERPROFILE\Marketwright-Forge"
$zip = Get-ChildItem "$dl\MarketwrightForge-*.zip" | Sort-Object LastWriteTime | Select-Object -Last 1
Expand-Archive $zip.FullName "$home2\code" -Force
Move-Item "$dl\marketwright-forge.key" "$home2\forge.key" -Force
Start-ScheduledTask -TaskName "Marketwright Forge"
```

The Forge then also takes that zip as its first signed update, which changes nothing.

## Checking the figures against the real house

`backtest.py` sets the Forge's sales beside two readings it didn't make: the searches (for each 15 minutes of your
scans an item was searched through, the units the searches saw sold and taken down) and your own sales from the
auction mail. It changes nothing.

```powershell
python "$env:USERPROFILE\Marketwright-Forge\code\forge\backtest.py" --data "$env:USERPROFILE\Marketwright-Forge" --names The
```

## Nothing is deleted

Every file the gaming PC sends stays in `inbox-done\` and, gzipped, in `raw\`. When a rule for reading them changes,
make the archive again from all of them (the old one is kept as `archive.sqlite.old`):

```powershell
python "$env:USERPROFILE\Marketwright-Forge\code\forge\forge.py" --data "$env:USERPROFILE\Marketwright-Forge" --rebuild
```

## Tests

```powershell
cd craftwright-marketwright\forge
python -m pytest -q
```

They use made-up saved files only. Loading the brain in Lua needs `lupa`, as `run_tests.py` does.
