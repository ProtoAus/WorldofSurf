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

    # The one launcher that may ship unsigned: a fixture pin for the mechanics, then the real pin's own refusals.
    $exe = Join-Path $good 'WOS-Launcher-0.1.48.exe'
    $pin = [ordered]@{ version = '9.9.9'; commit = $commit; sha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower(); size = $pe.Length
        url = 'https://invalid.example/u.exe'; run = 'https://invalid.example/run'; rustc = 'rustc 1.97.1'; target = 'x86_64-pc-windows-msvc' }
    Check 'unsigned: the approved file and commit are accepted, provenance says it is not signed' {
        $r = Use-UnsignedBootstrap $source $exe $pin
        ($r.provenance.builder -like '*not code-signed*') -and ($r.provenance.commit -ceq $commit) -and ($r.provenance.source_sha256 -ceq $srcSha) -and
            ($r.provenance.sha256 -ieq $pin.sha256) -and ($r.binary -ceq $exe)
    }
    Check 'unsigned: the next release can reuse it from the published record' {
        $u = (Use-UnsignedBootstrap $source $exe $pin).provenance
        $next = Fixture 'after-unsigned' $pe @{ rustc = $u.rustc; target = $u.target; sha256 = $u.sha256; builder = $u.builder }
        (Use-PublishedBootstrap $source $next).provenance.sha256 -ieq $pin.sha256
    }
    Check 'unsigned: another commit refused' { Throws { Use-UnsignedBootstrap ([ordered]@{ root = $root; commit = 'd' * 40; source_sha256 = $srcSha; dirty_source = @() }) $exe $pin } '*only launcher 9.9.9*' }
    Check 'unsigned: dirty source refused' { Throws { Use-UnsignedBootstrap $dirtyNow $exe $pin } '*dirty*' }
    Check 'unsigned: other bytes of the same size refused' { Throws { Use-UnsignedBootstrap $source (Join-Path $tamper 'WOS-Launcher-0.1.48.exe') $pin } '*not the approved launcher*' }
    Check 'unsigned: missing file refused, names the download' { Throws { Use-UnsignedBootstrap $source (Join-Path $root 'none.exe') $pin } '*missing*invalid.example/u.exe*' }
    Check 'release.ps1 assigns none of the names bootstrap.ps1 keeps in script scope (it dot-sources it; names ignore case)' {
        $lib = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'bootstrap.ps1')); $rel = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'release.ps1'))
        $names = @([regex]::Matches($lib, '(?m)^\$script:(\w+) = ') | ForEach-Object { $_.Groups[1].Value })
        $names.Count -ge 3 -and @($names | Where-Object { $rel -match "(?im)^\s*\`$(script:)?$_\s*=" }).Count -eq 0
    }
    Check 'unsigned: the real pin is launcher 0.1.12 and refuses the fixture' {
        ($script:UnsignedLauncherPin.version -ceq '0.1.12') -and
            (Throws { Use-UnsignedBootstrap $source $exe } '*only launcher 0.1.12*') -and
            (Throws { Use-UnsignedBootstrap ([ordered]@{ root = $root; commit = $script:UnsignedLauncherPin.commit; source_sha256 = $srcSha; dirty_source = @() }) $exe } '*not the approved launcher 0.1.12*')
    }

    if (-not (Test-WindowsHost)) {
        Check 'Invoke-NativeRaw: exit code and lines' {
            $r = Invoke-NativeRaw @('sh', '-c', 'echo one; echo two; exit 3')
            ($r.Rc -eq 3) -and ($r.Lines -join ',') -ceq 'one,two'
        }
    }

    # P1913: Use-CIBootstrap over offline fixtures of GitHub's run record and artifact zips. openssl makes a test root,
    # CA/B-style code-signing leaves and SignedData of Authenticode's content type and shape (SpcPeImageData, then the
    # SHA-256 DigestInfo); each refusal below is one guard's own message.
    if (-not (Test-WindowsHost) -and (Get-Command openssl -ErrorAction SilentlyContinue)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $pki = Join-Path $root 'pki'; New-Item -ItemType Directory -Path $pki | Out-Null
        function Ossl ([string[]]$a) { $out = & openssl @a 2>&1; if ($LASTEXITCODE) { throw "openssl $($a[0]): $out" } }
        $caKey = Join-Path $pki 'ca.key'; $caCrt = Join-Path $pki 'ca.crt'
        Ossl @('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', $caKey, '-out', $caCrt, '-subj', '/CN=WOS Test Root', '-days', '2',
            '-addext', 'basicConstraints=critical,CA:TRUE', '-addext', 'keyUsage=critical,keyCertSign')
        $script:serial = 1000
        function Leaf ([string]$tag, [string]$subj, [string]$eku = 'codeSigning', [switch]$Self) {
            $k = Join-Path $pki "$tag.key"; $c = Join-Path $pki "$tag.crt"; $csr = Join-Path $pki "$tag.csr"; $ext = Join-Path $pki "$tag.ext"
            [IO.File]::WriteAllText($ext, "basicConstraints=CA:FALSE`nkeyUsage=critical,digitalSignature`nextendedKeyUsage=$eku`n")
            Ossl @('req', '-new', '-newkey', 'rsa:2048', '-nodes', '-keyout', $k, '-subj', $subj, '-out', $csr)
            $script:serial++
            if ($Self) { Ossl @('x509', '-req', '-in', $csr, '-signkey', $k, '-out', $c, '-days', '2', '-extfile', $ext) }
            else { Ossl @('x509', '-req', '-in', $csr, '-CA', $caCrt, '-CAkey', $caKey, '-set_serial', "$script:serial", '-out', $c, '-days', '2', '-extfile', $ext) }
            @{ Crt = $c; Key = $k }
        }
        $good = Leaf 'good' '/O=SignPath Foundation/CN=SignPath Foundation'
        $other = Leaf 'other' '/O=Somebody Else/CN=Somebody Else'
        $evil = Leaf 'evil' '/O=Evil, CN=SignPath Foundation/CN=Attacker'
        $self = Leaf 'self' '/O=SignPath Foundation/CN=SignPath Foundation' -Self
        $near = Leaf 'near' '/O=SignPath Foundatiox/CN=SignPath Foundatiox'
        $tls = Leaf 'tls' '/O=SignPath Foundation/CN=SignPath Foundation' 'serverAuth'
        $twoCN = Leaf 'twocn' '/O=SignPath Foundation/CN=SignPath Foundation/CN=Other'
        # PE32+ (magic 0x20B, 16 data directories) with an empty security directory; 1001 bytes, so 7 bytes of padding.
        function PlainPE ([int]$dirs = 16) {
            $b = [byte[]]::new(1001); $b[0] = 0x4D; $b[1] = 0x5A; $b[60] = 64; $b[64] = 0x50; $b[65] = 0x45; $b[68] = 0x64; $b[69] = 0x86
            $b[88] = 0x0B; $b[89] = 0x02; $b[196] = $dirs; $b[600] = 7; return $b
        }
        $u = PlainPE
        function AuthHash ([byte[]]$img) {   # checksum 152..155 and security entry 232..239 left out
            $ih = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
            $ih.AppendData($img, 0, 152); $ih.AppendData($img, 156, 76); $ih.AppendData($img, 240, $img.Length - 240); $ih.GetHashAndReset()
        }
        $script:sigN = 0
        function Sign ([byte[]]$plain, $leaf, [string]$extra = '', [byte]$pad = 0, [int]$trail = 0, [byte[]]$hashOf = $null, [switch]$BreakSig, [byte]$rev = 2,
                       $second = $null, [int]$grow = 0, [switch]$IdData, [switch]$NotPE, [switch]$Sha384, [int]$tailJunk = 0, [int]$extraPad = 0, [int]$lenField = -1, [scriptblock]$p7Edit = $null) {
            $off = (($plain.Length + 7) -band -8) + $extraPad
            $img = [byte[]]::new($off); [Array]::Copy($plain, $img, $plain.Length); for ($i = $plain.Length; $i -lt $off; $i++) { $img[$i] = $pad }
            $h = AuthHash $(if ($hashOf) { $hashOf } else { $img })
            $script:sigN++; $cf = Join-Path $pki "c$script:sigN.bin"; $pf = Join-Path $pki "c$script:sigN.p7"
            # SpcAttributeTypeAndOptionalValue { SpcPeImageData OID (..2.1.15), {} }, DigestInfo { { sha256, NULL }, OCTET STRING }
            $spc = @(0x30, 0x0E, 0x06, 0x0A, 0x2B, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x01, $(if ($NotPE) { 0x19 } else { 0x0F }), 0x30, 0x00)
            $dig = @(0x30, 0x31, 0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, $(if ($Sha384) { 0x02 } else { 0x01 }), 0x05, 0x00, 0x04, 0x20)
            [IO.File]::WriteAllBytes($cf, [byte[]]($spc + $dig + $h + [byte[]]::new($tailJunk)))
            $a = @('cms', '-sign', '-binary', '-nodetach', '-outform', 'DER', '-econtent_type', '1.3.6.1.4.1.311.2.1.4', '-in', $cf, '-signer', $leaf.Crt, '-inkey', $leaf.Key, '-out', $pf)
            if ($IdData) { $a = @('smime', '-sign', '-binary', '-nodetach', '-outform', 'DER', '-in', $cf, '-signer', $leaf.Crt, '-inkey', $leaf.Key, '-out', $pf) }
            if ($second) { $a += @('-signer', $second.Crt, '-inkey', $second.Key) }
            if ($extra) { $a += @('-certfile', $extra) }
            Ossl $a
            $p7 = [IO.File]::ReadAllBytes($pf)
            if ($BreakSig) { $p7[$p7.Length - 1] = $p7[$p7.Length - 1] -bxor 1 }   # the SignerInfo signature ends the blob
            if ($p7Edit) { $p7 = [byte[]](& $p7Edit $p7) }
            $len = 8 + $p7.Length; $size = ($len + 7) -band -8; $lf = if ($lenField -ge 0) { $lenField } else { $len }
            $out = [byte[]]::new($off + $size + $trail); [Array]::Copy($img, $out, $off)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$lf), 0, $out, $off, 4); $out[$off + 5] = $rev; $out[$off + 6] = 0x02
            [Array]::Copy($p7, 0, $out, $off + 8, $p7.Length)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$off), 0, $out, 232, 4); [Array]::Copy([BitConverter]::GetBytes([uint32]($size + $grow)), 0, $out, 236, 4)
            $out[152] = 0x5A   # signtool rewrites the checksum
            return $out
        }
        $roots = @($caCrt); $runId = '4242'
        $signedGood = Sign $u $good
        function CIFixture ([string]$name, [hashtable]$run = @{}, [byte[]]$signed = $signedGood, [byte[]]$unsigned = $u, [hashtable]$prov = @{},
                            [string]$badDigest = '', [string]$twoEntries = '', [string]$dupArtifact = '', [hashtable]$artRun = @{}, [string]$entryName = '') {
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
                try {
                    $names = @($content[$n][0]); if ($n -ceq $twoEntries) { $names += 'extra.txt' }
                    if ($entryName -and $n -ceq 'WOS-Launcher-signed') { $names = @($entryName) }
                    foreach ($e in $names) { $s = $z.CreateEntry($e).Open(); try { $s.Write($content[$n][1], 0, $content[$n][1].Length) } finally { $s.Dispose() } }
                } finally { $z.Dispose() }
                $dg = 'sha256:' + (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
                if ($n -ceq $badDigest) { $dg = 'sha256:' + ('0' * 64) }
                $wr = @{ id = [long]$runId; head_sha = $commit }; if ($n -ceq 'WOS-Launcher-signed') { foreach ($k in $artRun.Keys) { $wr[$k] = $artRun[$k] } }
                [ordered]@{ name = $n; id = 1; digest = $dg; workflow_run = $wr }
                if ($n -ceq $dupArtifact) { [ordered]@{ name = $n; id = 2; digest = $dg; workflow_run = $wr } }
            }
            [IO.File]::WriteAllText((Join-Path $d 'artifacts.json'), (@{ artifacts = @($arts) } | ConvertTo-Json -Depth 5))
            return $d
        }
        function CI ([string]$dir, $src = $source) { Use-CIBootstrap $src $dir -Roots $roots }

        $ciGood = CIFixture 'good'
        Check 'CI: signed build of this commit accepted, provenance names the run, signer and issuer' {
            $r = CI $ciGood
            ($r.provenance.builder -like 'GitHub Actions ProtoAus/Quakers-Launcher run 4242 *signed by SignPath Foundation (issuer WOS Test Root)') -and
                ($r.provenance.target -ceq 'x86_64-pc-windows-msvc') -and ($r.provenance.commit -ceq $commit) -and
                ([Convert]::ToHexString([IO.File]::ReadAllBytes($r.binary)) -ceq [Convert]::ToHexString($signedGood))
        }
        $cases = [ordered]@{
            'another commit'                     = @{ f = { CIFixture 'commit' @{ head_sha = 'e' * 40 } }; m = '*not the Windows launcher source*' }
            'another workflow'                   = @{ f = { CIFixture 'wf' @{ path = '.github/workflows/other.yml' } }; m = '*not the windows workflow*' }
            'another repository'                 = @{ f = { CIFixture 'repo' @{ repository = @{ full_name = 'x/y' } } }; m = '*own code*' }
            'a fork''s code'                     = @{ f = { CIFixture 'fork' @{ head_repository = @{ full_name = 'x/Quakers-Launcher' } } }; m = '*own code*' }
            'another branch'                     = @{ f = { CIFixture 'branch' @{ head_branch = 'topic' } }; m = '*not on main*' }
            'a pull request run'                 = @{ f = { CIFixture 'pr' @{ event = 'pull_request' } }; m = '*not a manual run*' }
            'an unfinished run'                  = @{ f = { CIFixture 'running' @{ status = 'in_progress'; conclusion = 'success' } }; m = '*has not finished*' }
            'a failed run'                       = @{ f = { CIFixture 'failed' @{ conclusion = 'failure' } }; m = '*did not succeed*' }
            'two artifacts of one name'          = @{ f = { CIFixture 'dup' -dupArtifact 'WOS-Launcher-signed' }; m = '*has 2 artifacts named*' }
            'an artifact of another run'         = @{ f = { CIFixture 'artrun' -artRun @{ id = [long]99 } }; m = '*is not from run*' }
            'a zip that misses GitHub''s digest' = @{ f = { CIFixture 'digest' -badDigest 'WOS-Launcher-signed' }; m = '*GitHub''s digest*' }
            'a zip with two files'               = @{ f = { CIFixture 'twoent' -twoEntries 'WOS-Launcher-signed' }; m = '*must hold exactly*' }
            'provenance of another commit'       = @{ f = { CIFixture 'pcommit' -prov @{ commit = 'e' * 40 } }; m = '*names another commit*' }
            'provenance of another run'          = @{ f = { CIFixture 'prun' -prov @{ run_id = '1' } }; m = '*names another run*' }
            'provenance of another exe'          = @{ f = { CIFixture 'psha' -prov @{ unsigned_sha256 = 'f' * 64 } }; m = '*does not describe*' }
            'a non-Windows target'               = @{ f = { CIFixture 'ptarget' -prov @{ target = 'x86_64-unknown-linux-gnu' } }; m = '*is not Windows x86_64*' }
            'another signer, SignPath cert in the bag' = @{ f = { CIFixture 'signer' -signed (Sign $u $other $good.Crt) }; m = "*signed by 'Somebody Else'*" }
            'a CN smuggled inside O'             = @{ f = { CIFixture 'evil' -signed (Sign $u $evil) }; m = "*signed by 'Attacker'*" }
            'a self-signed SignPath name'        = @{ f = { CIFixture 'self' -signed (Sign $u $self) }; m = '*code-signing certificate chained to a pinned root*' }
            'a renamed certificate'              = @{ f = {
                    $b = Sign $u $near; $hex = [Convert]::ToHexString($b)
                    $from = [Convert]::ToHexString([Text.Encoding]::ASCII.GetBytes('SignPath Foundatiox')); $to = [Convert]::ToHexString([Text.Encoding]::ASCII.GetBytes('SignPath Foundation'))
                    CIFixture 'renamed' -signed ([Convert]::FromHexString($hex.Replace($from, $to))) }; m = '*code-signing certificate chained to a pinned root*' }
            'a certificate not for code signing' = @{ f = { CIFixture 'tls' -signed (Sign $u $tls) }; m = '*code-signing certificate chained to a pinned root*' }
            'a certificate with two CNs'         = @{ f = { CIFixture 'twocn' -signed (Sign $u $twoCN) }; m = "*signed by 'SignPath Foundation', 'Other'*" }
            'a non-Authenticode content type'    = @{ f = { CIFixture 'iddata' -signed (Sign $u $good -IdData) }; m = '*not Authenticode (content type)*' }
            'content that is not a PE digest'    = @{ f = { CIFixture 'notpe' -signed (Sign $u $good -NotPE) }; m = '*not a PE image digest*' }
            'a digest that is not SHA-256'       = @{ f = { CIFixture 'sha384' -signed (Sign $u $good -Sha384) }; m = '*made for another file*' }
            'bytes after the digest'             = @{ f = { CIFixture 'junk' -signed (Sign $u $good -tailJunk 2) }; m = '*made for another file*' }
            'a WIN_CERTIFICATE length under 16'  = @{ f = { CIFixture 'len' -signed (Sign $u $good -lenField 8) }; m = '*not a PKCS#7 WIN_CERTIFICATE*' }
            'padding of 8 bytes or more'         = @{ f = { CIFixture 'pad8' -signed (Sign $u $good -extraPad 8) }; m = '*beyond its signature*' }
            'an "unsigned" build ending in the signature' = @{ f = { $cu = [byte[]]$signedGood.Clone(); [Array]::Clear($cu, 232, 8)
                    CIFixture 'carries' -unsigned $cu }; m = '*beyond its signature*' }
            'an artifact of another commit'      = @{ f = { CIFixture 'artsha' -artRun @{ head_sha = 'e' * 40 } }; m = '*is not from run*' }
            'a zip entry of another name'        = @{ f = { CIFixture 'entry' -entryName 'Other.exe' }; m = '*must hold exactly*' }
            'a signature made for another file'  = @{ f = { $o = Sign (PlainPE) $good; $x = [byte[]]$u.Clone(); $x[700] = 1
                    $xi = [byte[]]::new(1008); [Array]::Copy($x, $xi, 1001); CIFixture 'otherfile' -signed (Sign $u $good -hashOf $xi) }; m = '*made for another file*' }
            'a broken signature'                 = @{ f = { CIFixture 'broken' -signed (Sign $u $good -BreakSig) }; m = '*does not verify*' }
            'an unsigned exe'                    = @{ f = { CIFixture 'nosig' -signed $u }; m = '*carries no signature*' }
            'a signature that is not PKCS#7'     = @{ f = { CIFixture 'garbage' -signed (Sign $u $good -p7Edit { param($x) $g = [byte[]]$x.Clone(); for ($i = 0; $i -lt 64; $i++) { $g[$i] = 0x31 }; $g }) }; m = '*not PKCS#7 SignedData*' }
            'a content type under the wrong tag' = @{ f = { CIFixture 'tag' -signed (Sign $u $good -p7Edit { param($x)
                    $hx = [Convert]::ToHexString($x); $i = $hx.IndexOf('060A2B060104018237020104'); if ($i -lt 0 -or $i % 2) { throw 'fixture: OID not found' }
                    $y = [byte[]]$x.Clone(); $y[$i / 2] = 0x04; $y }) }; m = '*not PKCS#7 SignedData*' }
            'a truncated signature'              = @{ f = { CIFixture 'trunc' -signed (Sign $u $good -p7Edit { param($x) $x[0..39] }) }; m = '*not PKCS#7 SignedData*' }
            'a bad WIN_CERTIFICATE header'       = @{ f = { CIFixture 'rev' -signed (Sign $u $good -rev 1) }; m = '*not a PKCS#7 WIN_CERTIFICATE*' }
            'data after the signature'           = @{ f = { CIFixture 'trail' -signed (Sign $u $good -trail 64) }; m = '*beyond its signature*' }
            'non-zero padding'                   = @{ f = { CIFixture 'pad' -signed (Sign $u $good -pad 0x41) }; m = '*beyond its signature*' }
            'an "unsigned" build already signed' = @{ f = { $su = Sign $u $good; CIFixture 'presigned' -signed (Sign $su $good) -unsigned $su }; m = '*beyond its signature*' }
            'a table that runs past the file'    = @{ f = { CIFixture 'grow' -signed (Sign $u $good -grow 64) }; m = '*runs past the file*' }
            'two signers'                        = @{ f = { CIFixture 'two' -signed (Sign $u $good -second $other) }; m = '*exactly one signer*' }
            'a PE without a security slot'       = @{ f = { $p4 = PlainPE 4; CIFixture 'slots' -signed (Sign $p4 $good) -unsigned $p4 }; m = '*no security directory slot*' }
        }
        foreach ($k in $cases.Keys) { $c = $cases[$k]; $d = & $c.f; Check "CI: $k refused" { Throws { CI $d } $c.m } }
        $u2 = [byte[]]$u.Clone(); $u2[600] = 8
        $ciSwap = CIFixture 'swap' -signed (Sign $u2 $good)
        Check 'CI: a signed exe that is not the run''s unsigned build refused' { Throws { CI $ciSwap } '*beyond its signature*' }
        Check 'CI: dirty source refused' { Throws { CI $ciGood $dirtyNow } '*dirty*' }
        Check 'CI: no pinned roots refused' { Throws { Use-CIBootstrap $source $ciGood -Roots @() } '*no code-signing root is pinned*' }
        Check 'CI: an existing download folder refused' { Throws { Get-CIBootstrapRun '4242' $ciGood } '*exists*' }
        Check 'CI: a run id that is not a number refused' { Throws { Get-CIBootstrapRun '12;rm' (Join-Path $root 'x') } '*not a GitHub Actions run id*' }
        Check 'CI: the default (pinned) roots do not trust the test root' { Throws { Use-CIBootstrap $source $ciGood } '*pinned*' }
        $ciMut = Join-Path $root 'bootstrap-ci-mutant.ps1'
        $ciText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'bootstrap.ps1'))
        $ciGuard = 'if (-not (Test-PESignedFrom $files['
        if (-not $ciText.Contains($ciGuard)) { throw 'CI mutation control: guard text not found' }
        [IO.File]::WriteAllText($ciMut, $ciText.Replace($ciGuard, 'if ($false -and (Test-PESignedFrom $files['))
        . $ciMut
        Check 'CI mutation control: the signed-from check is what refuses a swapped exe' { $null -ne (CI $ciSwap) }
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
