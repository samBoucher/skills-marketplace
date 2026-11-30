# check.ps1 (rename from check.ps1.example to use it): `vmt apply <vm dir> --fixture <name>` runs it in the guest, with
# $Dir set to the fixture's folder there. Throw when the fixture can't be used from the VM, with a line that says why.
# Print nothing secret.
$ErrorActionPreference = 'Stop'
# Example: the server answers.
$url = 'https://lab-dvls.example.local/dvls/'
try {
    Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20 | Out-Null
} catch {
    throw "$url does not answer from the VM (VPN on the Mac? the guest trusts its certificate?): $($_.Exception.Message)"
}
