# =============================================================================
# cstoolslib.pl -- central CS tools registry + GitHub download (System > CS Tools)
# (c) napp-it.org 2026
#
# cs-aihelp / cs-sleeper are NOT bundled in napp-it cs; their daemon binaries
# are downloaded from the GitHub release and installed KEEPING the OS
# structure: _my/tools/<tool>/<platform>.<arch>/<tool>[.exe]
# (legacy flat installs at _my/tools/<tool>[.exe] are still found).
#
# cs_26.08.31: FRONTEND vs MEMBER split (Gea: "helpdesk daemon wird nur auf
# frontend benoetigt"):
#   - registry flag frontend => 1  -> tool runs next to the GUI (cs-aihelp,
#     loopback 127.0.0.1:45555): installed/checked in the FRONTEND
#     $wpath/_my/tools/... with the frontend OS/arch.
#   - all other tools run ON THE MEMBER: installed/checked under
#     /opt/csweb-gui/_my/tools/... on the selected member (frontend downloads
#     + extracts, then pushes via rcmd:writefile base64 -- the member needs no
#     internet access; Unix binaries are chmod 0755 by the frontend).
# =============================================================================

use strict;
use vars qw($wpath $tpath %current);
use HTTP::Tiny;
use JSON::PP qw(decode_json);
use File::Copy qw(copy);
use File::Path qw(make_path remove_tree);
use MIME::Base64 qw(encode_base64);

################  registry: every entry needs a GitHub release with assets.
# kind = 'tar'  -> assets "<asset>-<platform>.<arch>.tar.gz" (archive root
#                  "<platform>.<arch>/<asset>[.exe]")
# kind = 'raw'  -> assets "<asset>-<assetPlatform>-<arch>[.exe]" (raw binary)
# tok           -> optional map: detected platform => asset platform token
#                  (cs-stream and cs-freeze4snap use 'windows' and ship every platform)
sub cstools_registry {
    return [
        { key => 'aihelp',  name => 'cs-aihelp (AI Helpdesk)',
          repo => 'guenther-alka/cs-aihelp',  asset => 'cs-aihelp',  subdir => 'cs-aihelp',
          module => 1, kind => 'tar',
          frontend => 1,   # runs next to the GUI (loopback 127.0.0.1:45555), NOT on members
          desc => 'AI Helpdesk Go daemon -- AI core, /ask, Level 2 exec proposer.' },
        { key => 'sleeper', name => 'cs-sleeper (disk spin-down)',
          repo => 'guenther-alka/cs-sleeper', asset => 'cs-sleeper', subdir => 'cs-sleeper',
          module => 0, kind => 'tar',
          desc => 'Disk spin-down / wake-up daemon (System > Power).' },
        { key => 'sync', name => 'cs-sync (realtime sync)',
          repo => 'guenther-alka/cs-sync', asset => 'cs-sync', subdir => 'cs-sync',
          module => 0, kind => 'tar',
          desc => 'Realtime sync service (System > Services > Realtime Sync).' },
        { key => 'send', name => 'cs-send (mail / notify)',
          repo => 'guenther-alka/cs-send', asset => 'cs-send', subdir => 'cs-send',
          module => 0, kind => 'tar',
          desc => 'Notification / mail helper.' },
        { key => 'stream', name => 'cs-stream (event stream)',
          repo => 'guenther-alka/cs-stream', asset => 'cs-stream', subdir => 'cs-stream',
          module => 0, kind => 'raw',
          # cs_26.08.26 (Gea: "cs-stream ist any os"): release ships assets
          # for every platform cstools_platform() can detect -- linux,
          # windows, freebsd, illumos, solaris, darwin -- so map all of
          # them explicitly instead of windows-only (verified against the
          # actual GitHub release asset names).
          tok => { mswin => 'windows', linux => 'linux', illumos => 'illumos',
                   solaris => 'solaris', freebsd => 'freebsd', darwin => 'darwin' },
          desc => 'Event stream service.' },
        { key => 'freeze4snap', name => 'cs-freeze4snap (member: Proxmox freeze / ESXi)',
          repo => 'guenther-alka/cs-freeze4snap', asset => 'cs-freeze4snap', subdir => 'cs-freeze4snap',
          module => 0, kind => 'raw',
          # cs_26.09.20 (Gea: "freeze4snap laesst sich nicht herunterladen (Windows->Proxmox only)"): since v1.1.0 the release ships
          # cs-freeze4snap-<os>-<arch>[.exe] for linux amd64/arm64, darwin amd64/arm64, windows, freebsd, illumos, solaris, so the member
          # entry is offered on every member OS. The Proxmox freeze (job setting Freeze VM prior snap = proxmox) still only works on a Linux/Proxmox member.
          tok => { mswin => 'windows', linux => 'linux', darwin => 'darwin', illumos => 'illumos', solaris => 'solaris', freebsd => 'freebsd' },
          desc => 'cs-freeze4snap on a member: Proxmox VM/LXC freeze (job setting Freeze VM prior snap = proxmox, Linux/Proxmox member only, tool >= 1.2.0 for freeze chains) and ESXi hotsnap runs from that member (any OS). For freeze=esxi (tool runs on the frontend, see snaplib_frontend_tool()) select the frontend itself as member (ex "localhost") and download it there.' },
        # cs_rc_26.09.22.52 (Gea: "doppelter download macht keinen Sinn, verwirrt nur, da
        # immer download fuer member erfolgt"): the separate frontend=>1 'freeze4snap_fe'
        # entry (ESXi hotsnaps, installed next to the GUI) was removed again -- it made two
        # confusingly similar rows for the same GitHub repo/binary. There is now only ONE
        # entry, always downloaded for the currently selected member; to install the binary
        # at the fixed frontend path snaplib_frontend_tool() needs for freeze=esxi
        # (<csweb-gui>/_my/tools/cs-freeze4snap/<platform>.<arch>/), select the frontend's
        # own member entry (ex "localhost") in the member picker first, same as any other
        # member, then download -- no automatic dual-install, no separate UI row.
        { key => 'imageindex', name => 'cs-imageindex (photo/video indexer, large background download, you can close page)',
          repo => 'guenther-alka/cs-imageindex', asset => 'cs-imageindex', subdir => 'cs-imageindex',
          module => 0, kind => 'tar', models => 1, tools => 1,
          noall => 1,      # ~130 MB incl. ffmpeg: NOT part of "download/update all" (own button only)
          tok => { mswin => 'mswin', linux => 'linux', darwin => 'darwin', illumos => 'illumos' },
          desc => 'Photo/video folder indexer: EXIF/GPS, vision-LLM scene description, face recognition.' },
        { key => 'console', name => 'cs-console (interactive fullscreen TTY)',
          repo => 'guenther-alka/cs-console', asset => 'cs-console', subdir => 'cs-console',
          module => 0, kind => 'raw',
          # cs_26.09.05: releases published -- assets
          # cs-console-<os>-<arch>[.exe] for windows/linux/darwin/freebsd/
          # illumos/solaris (amd64; darwin+linux also arm64), published since
          # v0.5.6. illumos/solaris are built manually (no GitHub runner).
          # Binary layout matches server.pl's _get_tty/_server_platform path
          # ($platform.$arch/cs-console$ext under _my/tools/cs-console).
          tok => { mswin => 'windows', linux => 'linux', darwin => 'darwin', illumos => 'illumos', freebsd => 'freebsd', solaris => 'solaris' },
          desc => 'Interactive PTY/console backend for System > Console and AI Helpdesk console mode -- spawned on demand by server.pl (get_tty verb wired in, see cs-console.info). v0.5.6 release published (windows/linux/darwin/freebsd/illumos/solaris; amd64, linux+darwin also arm64).' },
        # cs_rc_26.10.01.1 (Gea: "About > download cs tools um cs-team ergaenzen"): cs-team (collaboration
        # server: calendar/CalDAV, calc, text, files/WebDAV, tasks, chat) -- release assets
        # cs-team-<os>-<arch>[.exe] for windows/linux(amd64,arm64)/darwin(amd64,arm64)/freebsd/illumos/solaris
        # (v0.10.3+, 8 variants + checksums.sha256). Start/stop: System > Services > 17_cs-team (binary path
        # _my/tools/cs-team/<platform>.<arch>/cs-team[.exe]). "cs-team version" prints the version (>= 0.10.3).
        { key => 'team', name => 'cs-team (calendar, calc, text, files, tasks, chat)',
          repo => 'guenther-alka/cs-team', asset => 'cs-team', subdir => 'cs-team',
          module => 0, kind => 'raw',
          tok => { mswin => 'windows', linux => 'linux', darwin => 'darwin', illumos => 'illumos', solaris => 'solaris', freebsd => 'freebsd' },
          desc => 'Team server (Nextcloud light): CalDAV calendar, calc, text, files/WebDAV, tasks, chat; web UI. Start/stop and start parameters: System > Services > cs-team; mail server and DynDNS address are set in cs-team itself (Settings).' },
        # cs_rc_26.10.08.03 (Gea: "cs-s3gateway in About > Download CS Tools aufnehmen"): cs-s3gateway (read-only S3 access to ZFS
        # snapshots <dataset>/.zfs/snapshot and ordinary folders, built-in web page) -- release assets
        # cs-s3gateway-<os>-<arch>[.exe] for windows/linux(amd64,arm64)/darwin(amd64,arm64)/freebsd/illumos/solaris (v0.2.0, 8 variants +
        # checksums.sha256). Start/stop: System > Services > 18_cs-s3gateway (binary path _my/tools/cs-s3gateway/<platform>.<arch>/cs-s3gateway[.exe]).
        { key => 's3gateway', name => 'cs-s3gateway (read-only S3 / web access to ZFS snapshots and folders)',
          repo => 'guenther-alka/cs-s3gateway', asset => 'cs-s3gateway', subdir => 'cs-s3gateway',
          module => 0, kind => 'raw',
          tok => { mswin => 'windows', linux => 'linux', darwin => 'darwin', illumos => 'illumos', solaris => 'solaris', freebsd => 'freebsd' },
          desc => 'Read-only S3 gateway and web page for ZFS snapshots (<dataset>/.zfs/snapshot, every snapshot a folder) and ordinary folders, with the credentials and PEM of RustFS (WinSCP, rclone, restic, browser). Start/stop, idle timeout and buckets: System > Services > CS-S3 Gateway.' },
    ];
}

sub cstools_entry {
    my ($key) = @_;
    for my $e (@{cstools_registry()}) { return $e if $e->{key} eq $key; }
    return undef;
}

# asset platform token for the detected platform ('' = no asset for this OS)
sub cstools_asset_platform {
    my ($e, $platform) = @_;
    return ($e->{tok} ? ($e->{tok}{$platform} // '') : $platform);
}

################  platform detection -> (platform, arch, ext)
sub cstools_platform {
    my $os = lc($^O);
    my $platform = 'linux';
    $platform = 'mswin'   if $os =~ /mswin|win32|cygwin/;
    $platform = 'solaris' if $os =~ /solaris/;
    $platform = 'freebsd' if $os =~ /freebsd/;
    $platform = 'darwin'  if $os =~ /darwin/;
    if ($os =~ /solaris/) {
        my $o = `uname -o 2>/dev/null`;
        $platform = 'illumos' if defined $o && $o =~ /illumos/i;
    }
    my $arch = 'amd64';
    my $m = `uname -m 2>/dev/null`;
    $arch = 'arm64' if defined $m && $m =~ /aarch64|arm64/i;
    if ($platform eq 'mswin' && (($ENV{PROCESSOR_ARCHITECTURE} // '') =~ /ARM/i)) {
        $arch = 'arm64';
    }
    my $ext = ($platform eq 'mswin') ? '.exe' : '';
    return ($platform, $arch, $ext);
}

################  member-aware platform/arch + rcmd:writefile push
# The cs-* daemon binaries run on the MEMBER (managed server), not on the
# frontend. Platform/arch and the install target must therefore use the
# selected member: /opt/csweb-gui/_my/tools/... is uniform on all platforms
# (on Windows the leading-slash path maps to the current drive).
sub cstools_member_platform {
    # Derive from $current{'on'} (family;distro;...) -- $current{'fn'} is NOT
    # set for illumos members (family always reports "solaris", distro="Illumos").
    my $on = $current{'on'} // '';
    my ($fam, $dn) = split(/;/, $on);
    my $platform = 'linux';
    $platform = 'mswin'     if $fam =~ /^mswin/i;
    $platform = 'darwin'    if $fam =~ /^darwin/i;
    $platform = 'freebsd'   if $fam =~ /^freebsd/i;
    $platform = 'openbsd'   if $fam =~ /^openbsd/i;
    $platform = 'netbsd'    if $fam =~ /^netbsd/i;
    $platform = 'dragonfly' if $fam =~ /^dragonfly/i;
    $platform = 'illumos'   if $fam =~ /^illumos/i;
    if ($fam =~ /^solaris/i) {
        $platform = ($dn =~ /Illumos/i) ? 'illumos' : 'solaris';
    }
    my $arch = 'amd64';
    if ($platform eq 'mswin') {
        my $pa = &exe('echo $env:PROCESSOR_ARCHITECTURE') // '';
        $arch = 'arm64' if $pa =~ /ARM/i;
    } else {
        my $m = &exe('uname -m 2>/dev/null') // '';
        $arch = 'arm64' if $m =~ /aarch64|arm64/i;
    }
    my $ext = ($platform eq 'mswin') ? '.exe' : '';
    return ($platform, $arch, $ext);
}

# push a file to the member via rcmd:writefile (base64 over the management
# socket, &exe targets the selected member); returns true on success.
sub cstools_member_write {
    my ($path, $data) = @_;
    my $b64 = 'b64:' . encode_base64($data, '');
    # note: ${path}${b64} braces are REQUIRED -- "$path::$b64" would be parsed
    # as the package-qualified "$path::b64" (empty) and swallow the file path.
    my $r = &exe("rcmd:writefile::${path}::${b64}::EndOfFile::") // '';
    return ($r !~ /^error::/i);
}

# member file-exists check (Windows member: PowerShell Test-Path)
sub cstools_member_has {
    my ($path) = @_;
    my $fn = $current{'fn'} // '';
    my $cmd = ($fn =~ /^windows?$/i)
        ? "if (Test-Path -LiteralPath '$path') { 'yes' } else { 'no' }"
        : "test -f '$path' && echo yes || echo no";
    my $r = &exe($cmd) // '';
    return ($r =~ /yes/i) ? 1 : 0;
}

# member binary version probe (version, fallback --version)
sub cstools_member_ver {
    my ($bin) = @_;
    my $fn = $current{'fn'} // '';
    my $q = ($fn =~ /^windows?$/i) ? "\"$bin\"" : "'$bin'";
    my $ver = &exe("$q version 2>&1") // '';
    $ver =~ s/^\s+|\s+$//g;
    if ($ver eq '' || $ver =~ /error|usage/i) {
        $ver = &exe("$q --version 2>&1") // '';
        $ver =~ s/^\s+|\s+$//g;
    }
    $ver = '?' if $ver eq '' || $ver =~ /error|usage/i;
    return $ver;
}

################  robust HTTPS: HTTP::Tiny -> PowerShell (Win) / curl-wget (Unix)
# Some installs lack working HTTPS in the bundled HTTP::Tiny (e.g. a broken
# Net::SSLeay on Windows); fall back to the system downloader.
sub _cstools_base {
    my $w = (defined $wpath && $wpath ne '') ? $wpath : '/opt/csweb-gui';
    return (defined $tpath && $tpath ne '') ? $tpath : "$w/tmp";
}

# (ok, content) -- for small responses (GitHub API JSON)
sub cstools_https_get {
    my ($url, $timeout) = @_;
    $timeout ||= 60;
    my $u = HTTP::Tiny->new(timeout => $timeout, verify_SSL => 1);
    my $r = $u->get($url, { headers => { 'User-Agent' => 'cs-tools', 'Accept' => 'application/vnd.github+json' } });
    if (!$r->{success}) {
        $u = HTTP::Tiny->new(timeout => $timeout, verify_SSL => 0);
        $r = $u->get($url, { headers => { 'User-Agent' => 'cs-tools', 'Accept' => 'application/vnd.github+json' } });
    }
    return (1, $r->{content}) if $r->{success};
    my $tw = _cstools_base();
    make_path($tw);
    my $tmp = "$tw/cstool_http.tmp";
    if (cstools_https_save($url, $tmp, $timeout)) {
        my $c = '';
        if (open(my $fh, '<:raw', $tmp)) { local $/; $c = <$fh>; close $fh; }
        unlink $tmp;
        return (1, $c);
    }
    return (0, $r->{content} // "HTTP $r->{status}");
}

# (ok) -- download to a file (GitHub binaries)
sub cstools_https_save {
    my ($url, $path, $timeout) = @_;
    $timeout ||= 180;
    my $u = HTTP::Tiny->new(timeout => $timeout, verify_SSL => 1);
    my $r = $u->get($url, { headers => { 'User-Agent' => 'cs-tools' } });
    if (!$r->{success}) {
        $u = HTTP::Tiny->new(timeout => $timeout, verify_SSL => 0);
        $r = $u->get($url, { headers => { 'User-Agent' => 'cs-tools' } });
    }
    if ($r->{success}) {
        if (open(my $fh, '>:raw', $path)) { print $fh $r->{content}; close $fh; return 1; }
        return 0;
    }
    # system downloader fallback
    if ($^O =~ /MSWin/i) {
        my $r1 = system("powershell -NoProfile -Command \"\$ProgressPreference='SilentlyContinue'; try { Invoke-WebRequest -Uri '$url' -OutFile '$path' -UseBasicParsing -TimeoutSec $timeout } catch { exit 1 }\"");
        return $r1 == 0;
    }
    # -f: HTTP errors (e.g. a 504 from a proxy/CDN) must FAIL; without it curl exits 0 and
    # saves the error page as the downloaded file (cs_26.11.05: cs-team binary was a 92 byte 504 page)
    my $ok = system("curl -fsSL --max-time $timeout -o \"$path\" \"$url\"") == 0;
    $ok = (system("wget -q -T $timeout -O \"$path\" \"$url\"") == 0) unless $ok;
    return $ok;
}

################  GitHub latest release -> (tag, { asset => url }) or undef
sub cstools_release {
    my ($repo) = @_;
    my $api = "https://api.github.com/repos/$repo/releases/latest";
    my ($ok, $content) = cstools_https_get($api, 30);
    return undef unless $ok;
    my $data;
    eval { $data = decode_json($content) };
    return undef unless $data && ref $data eq 'HASH' && $data->{tag_name};
    my %asset;
    for my $a (@{$data->{assets} // []}) {
        next unless $a->{name} && $a->{browser_download_url};
        $asset{$a->{name}} = $a->{browser_download_url};
    }
    return ($data->{tag_name}, \%asset);
}

################  newest version with a 1h cache (_cfg/cstools_versions) --
# the menu lists 6 tools, each would cost a GitHub API call per load;
# cache avoids exhausting the unauthenticated rate limit (60/h).
sub cstools_latest_tag {
    my ($repo, $force) = @_;
    my $w = (defined $wpath && $wpath ne '') ? $wpath : '/opt/csweb-gui';
    make_path("$w/_cfg") unless -d "$w/_cfg";
    my $cachef = "$w/_cfg/cstools_versions";
    my %cache;
    if (open(my $fh, '<', $cachef)) {
        while (my $l = <$fh>) {
            chomp $l;
            $l =~ s/^\x{FEFF}//;   # strip UTF-8 BOM (user-edited files)
            next if $l =~ /^\s*#/;
            if ($l =~ /^(\S+)\s*=\s*(\S+)\s*$/) { $cache{$1} = $2; }
        }
        close $fh;
    }
    my $ts = $cache{"$repo.ts"} // 0;
    if (!$force && $ts && (time() - $ts) < 3600) {
        return $cache{$repo} // '';
    }
    my ($tag) = cstools_release($repo);
    if ($tag) {
        $cache{$repo}     = $tag;
        $cache{"$repo.ts"} = time();
        if (open(my $fh, '>', $cachef)) {
            for my $k (sort keys %cache) { print $fh "$k=$cache{$k}\n"; }
            close $fh;
            chmod(0600, $cachef) unless $^O =~ /MSWin/i;
        }
        return $tag;
    }
    return $cache{$repo} // '';   # fall back to the stale cache entry
}

################  installed state -> (present, version, bin_path)
# frontend tools (cs-aihelp) are checked on the FRONTEND, member tools on the
# selected MEMBER.
sub cstools_installed {
    my ($key) = @_;
    my $e = cstools_entry($key);
    return (0, '', '') unless $e;
    if ($e->{frontend}) {
        # frontend tool (cs-aihelp): installed next to the GUI, frontend OS
        my $w = (defined $wpath && $wpath ne '') ? $wpath : '/opt/csweb-gui';
        my ($platform, $arch, $ext) = cstools_platform();
        my $osbin = "$w/_my/tools/$e->{subdir}/$platform.$arch/$e->{asset}$ext";
        my $flat   = "$w/_my/tools/$e->{asset}$ext";
        my $bin = (-f $osbin) ? $osbin : ((-f $flat) ? $flat : $osbin);
        return (0, '', $bin) unless -f $bin;
        my $ver = `"$bin" version 2>&1`;
        $ver =~ s/^\s+|\s+$//g;
        # some tools (e.g. clap-based cs-imageindex) only expose --version
        if ($ver eq '' || $ver =~ /error|usage/i) {
            $ver = `"$bin" --version 2>&1`;
            $ver =~ s/^\s+|\s+$//g;
        }
        $ver = '?' if $ver eq '' || $ver =~ /error|usage/i;
        return (1, $ver, $bin);
    }
    # member tool: check the selected member's /opt/csweb-gui/_my
    my ($platform, $arch, $ext) = cstools_member_platform();
    my $osbin = "/opt/csweb-gui/_my/tools/$e->{subdir}/$platform.$arch/$e->{asset}$ext";
    my $flat   = "/opt/csweb-gui/_my/tools/$e->{asset}$ext";
    my $present = cstools_member_has($osbin);
    my $bin = $osbin;
    if (!$present) {
        $present = cstools_member_has($flat);
        $bin = $flat if $present;
    }
    return (0, '', $osbin) unless $present;
    my $ver = cstools_member_ver($bin);
    return (1, $ver, $bin);
}

################  download + install newest (keeps OS structure)
# Returns (ok, message). $dl_module = 1 also refreshes the Perl module files
# (aihelp only).
sub cstools_download {
    my ($key, $dl_module) = @_;
    my $e = cstools_entry($key);
    return (0, "Unbekanntes Tool: $key") unless $e;
    my $w = (defined $wpath && $wpath ne '') ? $wpath : '/opt/csweb-gui';
    my $tw = (defined $tpath && $tpath ne '') ? $tpath : "$w/tmp";
    make_path($tw);

    my ($tag, $assets) = cstools_release($e->{repo});
    return (0, "GitHub release nicht erreichbar (" . $e->{repo} . ").") unless $tag;
    my ($platform, $arch, $ext) = $e->{frontend}
        ? cstools_platform()         # frontend tool (cs-aihelp): frontend OS/arch
        : cstools_member_platform(); # member tool: selected member OS/arch
    my $asset_platform = cstools_asset_platform($e, $platform);
    return (0, "Kein Release-Asset fuer $platform/$arch ($tag) -- " . $e->{name} . " unterstuetzt dieses OS nicht.") if $asset_platform eq '';
    my $asset_name = ($e->{kind} eq 'raw')
        ? "$e->{asset}-$asset_platform-$arch$ext"        # cs-stream-windows-amd64.exe
        : "$e->{asset}-$asset_platform.$arch.tar.gz";    # cs-aihelp-mswin.amd64.tar.gz
    my $url = $assets->{$asset_name};
    return (0, "Kein Release-Asset ($asset_name) fuer $platform/$arch ($tag).") unless $url;

    my $u = undef;   # cstools_https_* handles the client internally
    my $dl = sub {
        my ($url2) = @_;
        return cstools_https_save($url2, "$tw/cstool_dl.tmp", 180) ? 1 : 0;
    };
    my $dok = $dl->($url);
    return (0, 'Download fehlgeschlagen.') unless $dok;

    # integrity check before anything is installed: an HTTP error page of a proxy/CDN must never
    # become a "binary" (cs_26.11.05). raw = executable (MZ on Windows, ELF on Unix; macOS not
    # checked), tar = gzip. Real Go binaries and archives are far larger than 100 kB.
    {
        my $sz = (-s "$tw/cstool_dl.tmp") || 0;
        my $magic = '';
        if (open(my $mf, '<:raw', "$tw/cstool_dl.tmp")) { read($mf, $magic, 4); close $mf; }
        my $magic_ok = ($e->{kind} eq 'raw')
            ? ($platform eq 'mswin' ? ($magic =~ /^MZ/ ? 1 : 0)
              : $platform eq 'darwin' ? 1
              : ($magic =~ /^\x7fELF/ ? 1 : 0))
            : ($magic =~ /^\x1f\x8b/ ? 1 : 0);
        if ($sz < 100_000 || !$magic_ok) {
            unlink "$tw/cstool_dl.tmp";
            return (0, "Download ungueltig ($sz Byte, keine gueltige Datei -- vermutlich eine HTTP-Fehlerseite). Nichts installiert, bitte erneut versuchen.");
        }
    }
    my $dst = "$tw/$asset_name";
    if (!rename("$tw/cstool_dl.tmp", $dst) && !(-f $dst)) {
        copy("$tw/cstool_dl.tmp", $dst) or return (0, "Kann $dst nicht schreiben.");
        unlink "$tw/cstool_dl.tmp";
    }

    # ---- install -----------------------------------------------------------
    # frontend tools (cs-aihelp) go to the FRONTEND _my (next to the GUI);
    # member tools go to /opt/csweb-gui/_my/tools/... ON THE MEMBER (pushed
    # via rcmd:writefile -- the member needs no internet access).
    my $osdir = $e->{frontend}
        ? "$w/_my/tools/$e->{subdir}/$platform.$arch"
        : "/opt/csweb-gui/_my/tools/$e->{subdir}/$platform.$arch";
    my $target = "$osdir/$e->{asset}$ext";
    my $is_win = ($platform eq 'mswin');

    # copy one file to its final location: local write (frontend tool) or
    # rcmd:writefile base64 push (member tool). $exec => chmod 0755 on Unix.
    my $put = sub {
        my ($src, $dst, $exec) = @_;
        my ($d, $fh, $oh);
        if (!open($fh, '<:raw', $src)) { warn "cstoolslib: cannot read $src: $!"; return 0; }
        local $/; $d = <$fh>; close $fh;
        if ($e->{frontend}) {
            my ($dir) = $dst =~ m{(.*)/[^/]+$};
            make_path($dir) unless -d $dir;
            if (!open($oh, '>:raw', $dst)) { warn "cstoolslib: cannot write $dst: $!"; return 0; }
            print $oh $d; close $oh;
            chmod(0755, $dst) if $exec && $^O !~ /MSWin/i;
            return 1;
        }
        return cstools_member_write($dst, $d) ? 1 : 0;
    };

    if ($e->{kind} eq 'raw') {
        # the downloaded file IS the binary
        $put->($dst, $target, 1) or return (0, "Kopieren nach $target fehlgeschlagen.");
        unlink $dst;
    } else {
        # tar archive: extract + copy/push the inner binary
        my $exdir = "$tw/cstool_$key";
        remove_tree($exdir) if -d $exdir;
        make_path($exdir);
        my $okx = (system("tar -xzf \"$dst\" -C \"$exdir\" 2>NUL") == 0);
        if (!$okx) { $okx = (system("gzip -dc \"$dst\" 2>NUL | tar -xf - -C \"$exdir\"") == 0); }
        unlink $dst;
        if (!$okx) { remove_tree($exdir); return (0, 'Archiv-Extraktion fehlgeschlagen.'); }
        my $bin = '';
        my $bindir = $exdir;
        if (-f "$exdir/$e->{asset}$ext") { $bin = "$exdir/$e->{asset}$ext"; }
        elsif (opendir(my $dh, $exdir)) {
            while (my $d = readdir $dh) {
                next if $d =~ /^\./;
                next unless -d "$exdir/$d";
                if (-f "$exdir/$d/$e->{asset}$ext") { $bin = "$exdir/$d/$e->{asset}$ext"; $bindir = "$exdir/$d"; last; }
            }
            closedir $dh;
        }
        if ($bin eq '') { remove_tree($exdir); return (0, 'Binary im Archiv nicht gefunden.'); }
        $put->($bin, $target, 1) or do { remove_tree($exdir); return (0, "Kopieren nach $target fehlgeschlagen."); };
        # optional bundled assets next to the binary (e.g. cs-imageindex models/)
        if ($e->{models} && opendir(my $mh, "$bindir/models")) {
            while (my $f = readdir $mh) {
                next if $f =~ /^\./;
                next unless -f "$bindir/models/$f";
                $put->("$bindir/models/$f", "$osdir/models/$f", 0) or warn "cstoolslib: cannot copy models/$f: $!";
            }
            closedir $mh;
        }
        # bundled runtime tools next to the binary (e.g. cs-imageindex ffmpeg/ffprobe)
        if ($e->{tools}) {
            for my $tool (qw(ffmpeg ffprobe)) {
                my $src = "$bindir/$tool$ext";
                if (-f $src) {
                    $put->($src, "$osdir/$tool$ext", 1) or warn "cstoolslib: cannot copy $tool$ext: $!";
                }
            }
        }
        remove_tree($exdir);
    }
    # member tools: ensure binaries are executable on the member (Unix)
    if (!$e->{frontend} && !$is_win) {
        &exe("chmod 755 '$target'");
        if ($e->{tools}) {
            for my $t (qw(ffmpeg ffprobe)) { &exe("chmod 755 '$osdir/$t'") if $t; }
        }
    }
    # refresh the latest-version cache for this repo
    cstools_latest_tag($e->{repo}, 1);

    my $msg = "$e->{name} installiert ($tag, $platform/$arch).";
    if ($dl_module && $e->{module}) {
        my $version = $tag; $version =~ s/^v//;
        my $murl = $assets->{"$e->{asset}-$version.tar.gz"} // $assets->{"$e->{asset}-$tag.tar.gz"};
        if ($murl) {
            my $mok = $dl->($murl);
            if ($mok) {
                my $mdst = "$tw/cstool_mod.tar.gz";
                if (rename("$tw/cstool_dl.tmp", $mdst) || copy("$tw/cstool_dl.tmp", $mdst)) {
                    unlink "$tw/cstool_dl.tmp";
                }
                my $mex = "$tw/cstool_mod";
                remove_tree($mex) if -d $mex;
                make_path($mex);
                my $okm = (system("tar -xzf \"$mdst\" -C \"$mex\" 2>NUL") == 0);
                if (!$okm) { $okm = (system("gzip -dc \"$mdst\" 2>NUL | tar -xf - -C \"$mex\"") == 0); }
                unlink $mdst;
                if ($okm) {
                    my $modroot = -d "$mex/cs-aihelp" ? "$mex/cs-aihelp" : $mex;
                    my @files = (
                        'data/menues/_lib/windows/aihelplib.pl',
                        'data/wwwroot/cgi-bin/cs-aihelp.pl',
                        'data/wwwroot/cgi-bin/cs-aihelp-exec.pl',
                        'data/menues/10_System/05_Services/12_AI_Helpdesk/action.pl',
                        'data/menues/05_Help/00_AI_Helpdesk/action.pl',
                        'data/howto.ai/ai-helpdesk.info',
                    );
                    my $n = 0;
                    for my $rel (@files) {
                        next unless -f "$modroot/$rel";
                        my $dstrel = "$w/$rel";
                        my ($dir) = $dstrel =~ m{(.*)/[^/]+$};
                        make_path($dir) unless -d $dir;
                        if (copy("$modroot/$rel", $dstrel)) { $n++; }
                    }
                    $msg .= " Module aktualisiert ($n Dateien).";
                }
                remove_tree($mex);
            }
        }
    }
    return (1, $msg);
}

1;

