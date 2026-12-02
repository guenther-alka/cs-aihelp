#!/opt/perl/bin/perl.exe
# =============================================================================
# cs-aihelp-exec.pl  --  Level 2: execute an AI-proposed command (confirmed)
#
# Session-gated CGI (same check as cs-aihelp.pl). The Go daemon only PROPOSES
# commands ([[ACTION]] block in /ask); execution happens here on the frontend
# via the existing encrypted &socket()/&exe() channel, after:
#   1. exec_access != ro
#   2. exec_deny  (always, wins)
#   3. exec_access=exec -> command class in exec_allow  (D2)
#   4. (UI has already confirmed every exec)
#
# Request JSON:  { id, member, cmd, sid }
# Response JSON: { ok, output }  or  { ok:0, error }
#
# sid (cs_26.12.02, security fix part 2, see CHANGELOG.md): under
# exec_access=console this is forwarded on to the Go daemon's /console/exec,
# which uses it to confirm the caller is driving ITS OWN already-unlocked
# console session (the secret cs-console.pl's ai_open action handed back to
# this browser), not merely any live session for the claimed member. Unused
# (and harmless if absent) under exec_access=exec/ro, which still go through
# the existing &socket() channel below.
# =============================================================================

use strict; use warnings;
use JSON::PP qw(decode_json encode_json);
use Fcntl qw(:flock);
use vars qw($tf $wpath $tpath $dpath %cfg %in %current %sys %zfs %disk $t $debug);

my $ver = "26.08.24_07:00";

$tf = "opt";
$wpath = "/$tf/csweb-gui";
$tpath = "$wpath/tmp";
$dpath = "$wpath/data";
mkdir $tpath unless -d $tpath;
$debug = 0;
%current = ( member_ip => '127.0.0.1' );

use lib "/opt/csweb-gui/data/cs_server/CGI";

{ my $_lib = (-f "$wpath/_my/_lib/socketlib.pl")
             ? "$wpath/_my/_lib/socketlib.pl"
             : "$dpath/menues/_lib/windows/socketlib.pl";
  require $_lib; }

{ my $_lib = (-f "$wpath/_my/_lib/aihelplib.pl")
             ? "$wpath/_my/_lib/aihelplib.pl"
             : "$dpath/menues/_lib/windows/aihelplib.pl";
  require $_lib; }

my $ai_log_on = 1;
{
    my %_lc = ai_cfg_read();
    $ai_log_on = (ai_trim($_lc{log} // 'on')) ne 'off' ? 1 : 0;
}
sub ai_log {
    return unless $ai_log_on;
    my $msg = shift // '';
    my $logf = "$tpath/cs-aihelp.log";
    if (open(my $fh, '>>', $logf)) {
        my @ts = localtime();
        printf $fh "%04d.%02d.%02d.%02d.%02d  %s\n",
            $ts[5]+1900, $ts[4]+1, $ts[3], $ts[2], $ts[1], $msg;
        close $fh;
    }
}

sub ReadParse {
    $| = 1;
    my $raw = '';
    my $len = $ENV{CONTENT_LENGTH} // 0;
    if ($len > 0) { read(STDIN, $raw, $len); }
    elsif (!$ENV{GATEWAY_INTERFACE}) { local $/ = undef; $raw = <STDIN> // ''; }
    return "Empty request body" unless $raw;
    eval { %in = %{ decode_json($raw) } };
    return "Invalid JSON: $@" if $@;
    return '';
}

my $perr = ReadParse();
if ($perr) {
    print "Content-Type: application/json\r\n\r\n"
        . encode_json({ ok => 0, error => $perr }) . "\n";
    exit;
}

my $sess_err = check_session($in{id} // '');
if ($sess_err) {
    print "Content-Type: application/json\r\n\r\n"
        . encode_json({ ok => 0, error => "Session: $sess_err" }) . "\n";
    exit;
}

# cs_rc_26.11.28 security: operator is view-only -> no command execution
# (same rule as admin.pl _operator_gate; allow with line "aihelp-exec" in
# _cfg/operator_menus.txt)
if (((split(/,/, $in{id} // ''))[0] // '') eq 'operator') {
    my $allowed = 0;
    if (open(my $fh, '<', "$wpath/_cfg/operator_menus.txt")) {
        while (my $l = <$fh>) { $l =~ s/#.*//; $l =~ s/^\s+|\s+$//g; $allowed = 1 if $l eq 'aihelp-exec'; }
        close $fh;
    }
    if (!$allowed) {
        ai_log("exec denied: operator");
        print "Content-Type: application/json\r\n\r\n"
            . encode_json({ ok => 0, error => 'Operator: read-only role, exec needs admin' }) . "\n";
        exit;
    }
}

my $member = $in{member} // 'localhost~127.0.0.1';
&load_group_auth($member);

my $cmd = ai_trim($in{cmd} // '');
if ($cmd eq '') {
    print "Content-Type: application/json\r\n\r\n"
        . encode_json({ ok => 0, error => 'no command' }) . "\n";
    exit;
}

# combined server-side gate: access + deny + allow + exec_mode
my ($allow_ok, $allow_err) = ai_exec_allowed($cmd);
if (!$allow_ok) {
    ai_log("exec denied: $allow_err (cmd_len=" . length($cmd) . ")");
    print "Content-Type: application/json\r\n\r\n"
        . encode_json({ ok => 0, error => $allow_err }) . "\n";
    exit;
}

my %acfg = ai_cfg_read();
my $exec_access = ai_trim($acfg{exec_access} // 'ro');

if ($exec_access eq 'console') {
    # cs_26.12.02 (security fix part 2, see CHANGELOG.md): route through the
    # live AI console session (Go daemon's /console/exec) instead of the
    # plain non-interactive &socket() dispatcher below -- this is what
    # actually makes exec_access=console mean "runs in the unlocked
    # interactive shell" rather than silently falling back to the same
    # one-shot execution exec_access=exec uses (see cs-console.info Finding
    # 4.2, which incorrectly claimed this wiring already existed).
    my $sid = $in{sid} // '';
    my $resp_raw = ai_daemon_call('/console/exec',
        encode_json({ member => $member, cmd => $cmd, sid => $sid }), 0);
    my $resp;
    eval { $resp = decode_json($resp_raw // '') } if defined $resp_raw && $resp_raw ne '';
    if (!$resp) {
        ai_log("exec console: daemon unreachable member=$member");
        print "Content-Type: application/json\r\n\r\n"
            . encode_json({ ok => 0, error => 'AI daemon unreachable' }) . "\n";
        exit;
    }
    if (!$resp->{ok}) {
        ai_log("exec console denied/failed: " . ($resp->{error} // '?') . " member=$member");
        print "Content-Type: application/json\r\n\r\n"
            . encode_json({ ok => 0, error => ($resp->{error} // 'exec failed') }) . "\n";
        exit;
    }
    my $out = defined $resp->{output} ? $resp->{output} : '';
    $out = substr($out, 0, 16000) if length($out) > 16000;   # cap output size
    ai_log("exec console ok: cmd_len=" . length($cmd) . " out_len=" . length($out) . " member=$member");
    print "Content-Type: application/json\r\n\r\n"
        . encode_json({ ok => 1, output => $out }) . "\n";
    exit;
}

# exec_access=exec (or legacy ro that somehow reached here): execute on the
# selected member via the existing encrypted socket channel.
my $ip = $current{member_ip} // '127.0.0.1';
my $out = '';
eval {
    $out = &socket($cmd, $ip, 120);
};
$out = defined $out ? $out : '';
$out = substr($out, 0, 16000) if length($out) > 16000;   # cap output size

ai_log("exec ok: cmd_len=" . length($cmd) . " out_len=" . length($out) . " member=$member");
print "Content-Type: application/json\r\n\r\n"
    . encode_json({ ok => 1, output => $out }) . "\n";
exit;
