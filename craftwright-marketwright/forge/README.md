# The Forge link for Marketwright

Marketwright in game keeps only the latest of everything. These scripts keep all of it on the Forge and send back what
weeks of it say. The data format is in `../docs/forge-link.md`. Python 3, nothing to install.

| Script | Runs on | What it does |
|---|---|---|
| `gamepc.py` | the gaming PC | When the game saves `Marketwright.lua` (every /reload and logout), sends a copy to the Forge. Puts the brain the Forge sends back into `Interface\AddOns\MarketwrightBrain`. On its first run it puts in a starter brain, which turns recording on. It only ever reads the saved file. |
| `forge.py` | the Forge | Takes each copy from Downloads, keeps it (gzipped, in `raw\`), reads it into `archive.sqlite`, works out sales, takedowns and re-ups, and sends the brain back. |
| `store.py`, `analyze.py`, `brain.py`, `luasv.py`, `pack.py`, `link.py` | | The archive, the rules (written out at the top of `analyze.py`), the brain file, the saved-file reader, Marketwright's packing, and sending. |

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

## Checking on it

- Gaming PC log: `%TEMP%\marketwright-gamepc.log` (each copy sent, each brain installed).
- Forge log: `C:\Users\ajish\Marketwright-Forge\forge.log` (each file read, how many new batches, each brain sent).
- Try either by hand once: add `--once` to the command.

## Updating the Forge's code

The Forge runs these scripts from a zip sent over Taildrop (`MarketwrightForge.zip`, the files above plus `backtest.py` under
`forge\`). With the new zip in Downloads, in PowerShell on the Forge:

```powershell
Stop-ScheduledTask -TaskName "Marketwright Forge"
Expand-Archive "$env:USERPROFILE\Downloads\MarketwrightForge.zip" "$env:USERPROFILE\Marketwright-Forge\code" -Force
Start-ScheduledTask -TaskName "Marketwright Forge"
```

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
