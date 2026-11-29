# test_bootstrap_reuse.ps1 -- falsifier for the Linux-host release path (bootstrap.ps1 Use-PublishedBootstrap,
# releaselib.ps1 Invoke-NativeRaw).
#
#   pwsh -NoProfile -File src/release/test_bootstrap_reuse.ps1
#
# Prints `N passed, M failed` and exits M. The mutation control loads a copy of bootstrap.ps1 with the source
# fingerprint check deleted and requires the "other source" refusal to fail there.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'releaselib.ps1')
. (Join-Path $PSScriptRoot 'bootstrap.ps1')

$script:pass = 0; $script:fail = 0
function Check ([string]$name, [scriptblock]$test) {
    $err = $null
    try { $ok = & $test } catch { $ok = $false; $err = $_.Exception.Message }
    if ($ok -eq $true) { $script:pass++ } else { $script:fail++; Write-Host "FAIL  $name$(if ($err) { "  ($err)" })" -ForegroundColor Red }
}
function Throws ([scriptblock]$b, [string]$like = '*') {
    try { & $b | Out-Null } catch { return $_.Exception.Message -like $like }
    return $false
}

$root = Join-Path ([IO.Path]::GetTempPath()) ('bootreuse-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
try {
    # A minimal x86-64 PE: MZ, e_lfanew = 64, "PE\0\0", machine 0x8664.
    $pe = [byte[]]::new(256); $pe[0] = 0x4D; $pe[1] = 0x5A; $pe[60] = 64
    $pe[64] = 0x50; $pe[65] = 0x45; $pe[68] = 0x64; $pe[69] = 0x86
    $commit = 'a' * 40; $srcSha = 'b' * 64
    function Fixture ([string]$name, [byte[]]$bytes, [hashtable]$over = @{}) {
        $d = Join-Path $root $name; New-Item -ItemType Directory -Path $d | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $d 'WOS-Launcher-0.1.48.exe'), $bytes)
        $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
        $b = [ordered]@{ commit = $commit; source_sha256 = $srcSha; dirty_source = @(); rustc = 'rustc 1.97.1'; target = 'x86_64-pc-windows-msvc'
            sha256 = $sha; builder = 'native Windows Cargo'; policy = 'p' }
        foreach ($k in $over.Keys) { $b[$k] = $over[$k] }
        $meta = [ordered]@{ version = '0.1.48'; bootstrap = $b
            bootstrap_downloads = @([ordered]@{ platform = 'win64'; name = 'WOS-Launcher-0.1.48.exe'; url = 'https://invalid.example/x'; sha256 = $sha.ToLower(); bytes = $bytes.Length }) }
        [IO.File]::WriteAllText((Join-Path $d 'version.json'), ($meta | ConvertTo-Json -Depth 6))
        return $d
    }
    $source = [ordered]@{ root = $root; commit = $commit; source_sha256 = $srcSha; dirty_source = @() }

    $good = Fixture 'good' $pe
    Check 'same source and bytes: accepted, provenance names the reuse' {
        $r = Use-PublishedBootstrap $source $good
        ($r.provenance.target -ceq 'x86_64-pc-windows-msvc') -and ($r.provenance.builder -like 'published 0.1.48 bootstrap reused*') -and
            ($r.provenance.commit -ceq $commit) -and (Test-Path -LiteralPath $r.binary)
    }
    Check 'no folder: refused' { Throws { Use-PublishedBootstrap $source '' } '*cannot build the Windows bootstrap*' }
    $other = Fixture 'other-source' $pe @{ source_sha256 = 'c' * 64 }
    Check 'other source fingerprint: refused' { Throws { Use-PublishedBootstrap $source $other } '*other source*' }
    $otherCommit = Fixture 'other-commit' $pe @{ commit = 'd' * 40 }
    Check 'other commit: refused' { Throws { Use-PublishedBootstrap $source $otherCommit } '*other source*' }
    $dirty = Fixture 'dirty' $pe @{ dirty_source = @(' M src/x.rs') }
    Check 'dirty published source: refused' { Throws { Use-PublishedBootstrap $source $dirty } '*dirty*' }
    $linux = Fixture 'linux-target' $pe @{ target = 'x86_64-unknown-linux-gnu' }
    Check 'non-Windows target: refused' { Throws { Use-PublishedBootstrap $source $linux } '*not Windows x86_64*' }
    $tamper = Fixture 'tampered' $pe
    $tb = [IO.File]::ReadAllBytes((Join-Path $tamper 'WOS-Launcher-0.1.48.exe')); $tb[200] = 1
    [IO.File]::WriteAllBytes((Join-Path $tamper 'WOS-Launcher-0.1.48.exe'), $tb)
    Check 'bytes that differ from the record: refused' { Throws { Use-PublishedBootstrap $source $tamper } '*does not hash*' }
    $notpe = [byte[]]::new(256); $notpe[0] = 0x7F; $notpe[1] = 0x45
    $elf = Fixture 'not-pe' $notpe
    Check 'not a PE file: refused' { Throws { Use-PublishedBootstrap $source $elf } '*not an x86-64 PE*' }
    $dirtyNow = [ordered]@{ root = $root; commit = $commit; source_sha256 = $srcSha; dirty_source = @('?? new.rs') }
    Check 'dirty current source: refused' { Throws { Use-PublishedBootstrap $dirtyNow $good } '*dirty*' }

    if (-not (Test-WindowsHost)) {
        Check 'Invoke-NativeRaw: exit code and lines' {
            $r = Invoke-NativeRaw @('sh', '-c', 'echo one; echo two; exit 3')
            ($r.Rc -eq 3) -and ($r.Lines -join ',') -ceq 'one,two'
        }
    }

    # P1913: Use-CIBootstrap over offline fixtures of GitHub's run record and artifact zips (openssl makes a certs-only
    # PKCS#7 for the signature; the Authenticode check itself is the CI run's Windows step).
    if (-not (Test-WindowsHost) -and (Get-Command openssl -ErrorAction SilentlyContinue)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        function P7 ([string]$cn) {
            $k = Join-Path $root "$cn.key"; $c = Join-Path $root "$cn.crt"; $o = Join-Path $root "$cn.p7"
            $null = & openssl req -x509 -newkey rsa:2048 -nodes -keyout $k -out $c -subj "/O=$cn/CN=$cn" -days 2 2>&1
            $null = & openssl crl2pkcs7 -nocrl -certfile $c -outform DER -out $o 2>&1
            return [IO.File]::ReadAllBytes($o)
        }
        # A PE32+ (magic 0x20B) with an empty security directory, then the same with a WIN_CERTIFICATE appended.
        $u = [byte[]]::new(1001); $u[0] = 0x4D; $u[1] = 0x5A; $u[60] = 64; $u[64] = 0x50; $u[65] = 0x45; $u[68] = 0x64; $u[69] = 0x86
        $u[88] = 0x0B; $u[89] = 0x02; $u[600] = 7
        function Sign ([byte[]]$plain, [byte[]]$p7) {
            $off = ($plain.Length + 7) -band -8; $len = 8 + $p7.Length; $size = ($len + 7) -band -8
            $out = [byte[]]::new($off + $size); [Array]::Copy($plain, $out, $plain.Length)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$len), 0, $out, $off, 4)
            $out[$off + 4] = 0x00; $out[$off + 5] = 0x02; $out[$off + 6] = 0x02; $out[$off + 7] = 0x00
            [Array]::Copy($p7, 0, $out, $off + 8, $p7.Length)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$off), 0, $out, 64 + 24 + 112 + 32, 4)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$size), 0, $out, 64 + 24 + 112 + 36, 4)
            $out[64 + 24 + 64] = 0x5A   # signtool rewrites the checksum
            return $out
        }
        $p7good = P7 'SignPath Foundation'; $p7other = P7 'Somebody Else'
        $runId = '4242'
        function CIFixture ([string]$name, [hashtable]$run = @{}, [byte[]]$signed = (Sign $u $p7good), [byte[]]$unsigned = $u, [hashtable]$prov = @{}, [string]$badDigest = '') {
            $d = Join-Path $root "ci-$name"; New-Item -ItemType Directory -Path $d | Out-Null
            $r = [ordered]@{ id = [long]$runId; head_sha = $commit; path = '.github/workflows/windows.yml'; head_branch = 'main'; event = 'workflow_dispatch'
                status = 'completed'; conclusion = 'success'; html_url = 'https://github.com/x/runs/4242'
                repository = @{ full_name = 'ProtoAus/Quakers-Launcher' }; head_repository = @{ full_name = 'ProtoAus/Quakers-Launcher' } }
            foreach ($k in $run.Keys) { $r[$k] = $run[$k] }
            [IO.File]::WriteAllText((Join-Path $d 'run.json'), ($r | ConvertTo-Json -Depth 5))
            $pv = [ordered]@{ commit = $commit; run_id = $runId; rustc = 'rustc 1.100.1'; target = 'x86_64-pc-windows-msvc'
                unsigned_sha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($unsigned)).ToLower() }
            foreach ($k in $prov.Keys) { $pv[$k] = $prov[$k] }
            $content = [ordered]@{ 'WOS-Launcher-signed' = @('WOS-Launcher.exe', $signed); 'WOS-Launcher-unsigned' = @('WOS-Launcher.exe', $unsigned)
                'provenance' = @('provenance.json', [Text.Encoding]::UTF8.GetBytes(($pv | ConvertTo-Json))) }
            $arts = foreach ($n in $content.Keys) {
                $zip = Join-Path $d "$n.zip"; $z = [IO.Compression.ZipFile]::Open($zip, 'Create')
                try { $s = $z.CreateEntry($content[$n][0]).Open(); try { $s.Write($content[$n][1], 0, $content[$n][1].Length) } finally { $s.Dispose() } } finally { $z.Dispose() }
                $dg = 'sha256:' + (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
                if ($n -ceq $badDigest) { $dg = 'sha256:' + ('0' * 64) }
                [ordered]@{ name = $n; id = 1; digest = $dg; workflow_run = @{ id = [long]$runId; head_sha = $commit } }
            }
            [IO.File]::WriteAllText((Join-Path $d 'artifacts.json'), (@{ artifacts = @($arts) } | ConvertTo-Json -Depth 5))
            return $d
        }
        $ciGood = CIFixture 'good'
        Check 'CI: signed build of this commit accepted, provenance names the run and signer' {
            $r = Use-CIBootstrap $source $ciGood
            ($r.provenance.builder -like 'GitHub Actions ProtoAus/Quakers-Launcher run 4242 *signed by SignPath Foundation') -and
                ($r.provenance.target -ceq 'x86_64-pc-windows-msvc') -and ($r.provenance.commit -ceq $commit) -and
                ([Convert]::ToHexString([IO.File]::ReadAllBytes($r.binary)) -ceq [Convert]::ToHexString((Sign $u $p7good)))
        }
        Check 'CI: another commit refused' { Throws { Use-CIBootstrap $source (CIFixture 'commit' @{ head_sha = 'e' * 40 }) } '*not the Windows launcher source*' }
        Check 'CI: a pull request run refused' { Throws { Use-CIBootstrap $source (CIFixture 'pr' @{ event = 'pull_request' }) } '*manual run on main*' }
        Check 'CI: another branch refused' { Throws { Use-CIBootstrap $source (CIFixture 'branch' @{ head_branch = 'topic' }) } '*manual run on main*' }
        Check 'CI: another workflow refused' { Throws { Use-CIBootstrap $source (CIFixture 'wf' @{ path = '.github/workflows/other.yml' }) } '*windows workflow*' }
        Check 'CI: a failed run refused' { Throws { Use-CIBootstrap $source (CIFixture 'failed' @{ conclusion = 'failure' }) } '*did not succeed*' }
        Check 'CI: a zip that misses GitHub''s digest refused' { Throws { Use-CIBootstrap $source (CIFixture 'digest' -badDigest 'WOS-Launcher-signed') } '*digest*' }
        Check 'CI: another signer refused' { Throws { Use-CIBootstrap $source (CIFixture 'signer' -signed (Sign $u $p7other)) } '*not signed by SignPath Foundation*' }
        Check 'CI: an unsigned exe refused' { Throws { Use-CIBootstrap $source (CIFixture 'nosig' -signed $u) } '*no signature*' }
        $u2 = [byte[]]$u.Clone(); $u2[600] = 8
        $ciSwap = CIFixture 'swap' -signed (Sign $u2 $p7good)
        Check 'CI: a signed exe that is not the run''s unsigned build refused' { Throws { Use-CIBootstrap $source $ciSwap } '*beyond its signature*' }
        Check 'CI: provenance of another exe refused' { Throws { Use-CIBootstrap $source (CIFixture 'prov' -prov @{ unsigned_sha256 = 'f' * 64 }) } '*does not describe*' }
        Check 'CI: dirty source refused' { Throws { Use-CIBootstrap $dirtyNow $ciGood } '*dirty*' }
        Check 'CI: a run id that is not a number refused' { Throws { Get-CIBootstrapRun '12;rm' (Join-Path $root 'x') } '*not a GitHub Actions run id*' }
        $ciMut = Join-Path $root 'bootstrap-ci-mutant.ps1'
        $ciText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'bootstrap.ps1'))
        $ciGuard = 'if (-not (Test-PESignedFrom $files['
        if (-not $ciText.Contains($ciGuard)) { throw 'CI mutation control: guard text not found' }
        [IO.File]::WriteAllText($ciMut, $ciText.Replace($ciGuard, 'if ($false -and (Test-PESignedFrom $files['))
        . $ciMut
        Check 'CI mutation control: the signed-from check is what refuses a swapped exe' { $null -ne (Use-CIBootstrap $source $ciSwap) }
        . (Join-Path $PSScriptRoot 'bootstrap.ps1')
    }

    # Mutation control: without the fingerprint check the other-source fixture must be accepted.
    $mut = Join-Path $root 'bootstrap-mutant.ps1'
    $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'bootstrap.ps1'))
    $guard = "if (`$b['commit'] -cne `$Source.commit -or `$b['source_sha256'] -cne `$Source.source_sha256) {"
    if (-not $text.Contains($guard)) { throw 'mutation control: guard text not found' }
    [IO.File]::WriteAllText($mut, $text.Replace($guard, 'if ($false) {'))
    . $mut
    Check 'mutation control: the fingerprint guard is what refuses other source' { -not (Throws { Use-PublishedBootstrap $source $other } '*other source*') }
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "$script:pass passed, $script:fail failed"
exit $script:fail
