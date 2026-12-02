#!
use strict;

################
# AI Helpdesk -- settings (System > Services > AI Helpdesk)
# (c) napp-it.org 2026
#
# Reads/writes /opt/csweb-gui/_cfg/cs-aihelp (flat key = value file,
# same pattern as the cs-sleeper service config). mode=free (default)
# works out of the box via Pollinations.AI -- free, no account, no key.
# mode=provider uses a user-configured endpoint + API key.
#
# Shared helpers: aihelplib.pl (config load/save, provider presets, chat UI).
# See data/howto.ai/ai-helpdesk.info for the full module documentation.

sub my_action {

    my ($out, $var);

    eval { &mylib_menue_system };
    &load_lib('aihelplib.pl');

    my $member = $in{'member'};
    my $base   = "/cgi-bin/admin.pl?id=$in{'id'}&member=$in{'member'}&l1=$in{'l1'}&l2=$in{'l2'}&l3=$in{'l3'}";

    print "<script language='javascript'>\$('#hl').html('AI Helpdesk -- $member')</script>\n";

    my %aicfg = ai_cfg_read();

    # ------------------------------------------------- daemon start/stop (L2)
    if (($in{'daemon'} // '') =~ /^(start|stop)$/) {
        my $w   = (defined $wpath && $wpath ne '') ? $wpath : '/opt/csweb-gui';
        my $bin = ai_daemon_bin();
        my $out = (-f $bin)
            ? `"$bin" $1 --config "$w/_cfg/cs-aihelp" 2>&1`
            : 'cs-aihelp daemon not installed -- download it under About > CS Tools Download';
        $out = ai_trim($out // '');
        print "<div style='color:#060;background:#dfd;border:1px solid #6a6;border-radius:4px;padding:6px 10px;display:inline-block'>"
            . ai_esc($out) . "</div><br><br>\n";
        print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 1500);</script>\n";
        &log_end;
        return;
    }

    # cs_rc_26.09.02_02 (Gea: "lokale AI Einstellungen stecken im Helpdesk
    # Menu, gehoeren da nicht hin"): Ollama start/stop moved to System >
    # Services > AI Local Setup -- the old "ollama" in{} handler that lived
    # here was removed along with the status tables further down.

    # ---------------------------------------------------------------- save
    if ($in{'answered'}) {
        my %kv;
        $kv{mode}       = ai_trim($in{'cfg_mode'}      // 'free');
        $kv{provider}   = ai_trim($in{'cfg_provider'}  // 'openai');
        $kv{endpoint}   = ai_trim($in{'cfg_endpoint'}  // '');
        $kv{model}      = ai_trim($in{'cfg_model'}     // '');
        $kv{api_key}    = ai_trim($in{'cfg_api_key'}   // '');
        $kv{mode2}      = ai_trim($in{'cfg_mode2'}     // '');
        $kv{provider2}  = ai_trim($in{'cfg_provider2'} // 'openai');
        $kv{endpoint2}  = ai_trim($in{'cfg_endpoint2'} // '');
        $kv{model2}     = ai_trim($in{'cfg_model2'}    // '');
        $kv{api_key2}   = ai_trim($in{'cfg_api_key2'}  // '');
        $kv{free_model2}= ai_trim($in{'cfg_free_model2'} // '');
        # Provider3 = vision provider for the Media Indexer job (cs-imageindex),
        # same layout as Provider1/2 (mode3/provider3 hidden fields + key
        # popup). Empty api_key3 keeps the current value (key store fallback:
        # cs-aihelp-provider-keys.txt, see job-index.pl vision_provider3_cfg).
        $kv{mode3}      = ai_trim($in{'cfg_mode3'}      // '');
        $kv{provider3}  = ai_trim($in{'cfg_provider3'}  // 'openai');
        $kv{endpoint3}  = ai_trim($in{'cfg_endpoint3'}  // '');
        $kv{model3}     = ai_trim($in{'cfg_model3'}     // '');
        # cs_26.08.29: Provider3 API key behaves like Provider1/2 -- a new key
        # from the popup is persisted to the per-endpoint key store AND the
        # config; empty keeps the key-store value for endpoint3 / current key.
        # (key-store save/lookup below, after $preset_name_for is defined)
        $kv{api_key3}   = ai_trim($in{'cfg_api_key3'}   // '');
        $kv{exec_mode}  = ai_trim($in{'cfg_exec_mode'} // 'confirm');
        $kv{exec_access}= ai_trim($in{'cfg_exec_access'} // 'ro');
        $kv{exec_allow} = ai_trim($in{'cfg_exec_allow'} // '');
        $kv{exec_deny}  = ai_trim($in{'cfg_exec_deny'} // 'zfs destroy|zpool destroy|rm -rf|dd |mkfs|format');
        $kv{autostart}  = ai_trim($in{'cfg_autostart'} // 'on');
        $kv{tool_use}   = ai_trim($in{'cfg_tool_use'}  // 'no');
        $kv{history}    = ai_trim($in{'cfg_history'} // 'month');
        my $ht = ai_trim($in{'cfg_history_turns'} // '10');
        $kv{history_turns} = ($ht =~ /^\d+$/ && $ht > 0) ? $ht : '10';
        $kv{free_model} = ai_trim($in{'cfg_free_model'} // '');
        # cs_26.08.25 (Gea: "openai hat kein free provider, openrouter aber
        # schon?" -- integrate OpenRouter as a 3rd mode=free fallback leg,
        # opt-in via key like api_key/api_key2: needs a free openrouter.ai
        # account, so unlike Ollama/Pollinations it's not on by default).
        $kv{openrouter_key}   = ai_trim($in{'cfg_openrouter_key'}   // '');
        $kv{openrouter_model} = ai_trim($in{'cfg_openrouter_model'} // '');
        $kv{widget}     = ai_trim($in{'cfg_widget'} // 'on');
        my $il = ai_trim($in{'cfg_widget_input_lines'} // '1');
        $kv{widget_input_lines} = ($il =~ /^\d+$/ && $il >= 1 && $il <= 10) ? $il : '1';
        my $ah = ai_trim($in{'cfg_widget_answer_height'} // '220');
        $kv{widget_answer_height} = ($ah =~ /^\d+$/ && $ah >= 100 && $ah <= 1200) ? $ah : '220';
        $kv{research}   = ai_trim($in{'cfg_research'} // 'ddg');
        my $rm = ai_trim($in{'cfg_research_max'} // '5');
        $kv{research_max} = ($rm =~ /^\d+$/ && $rm > 0) ? $rm : '5';
        # cs_26.08.26_3 (Gea KISS: "research endpoint: es gibt nur noch
        # provider wahl, keine manuelle eintraege, kann weg" + "Fallback:
        # nein, entweder ein provider funktioniert oder eben nicht") --
        # both fields removed from the UI; forced here regardless of any
        # stray form data, not just defaulted, so old bookmarked/scripted
        # posts can't resurrect them either. research_endpoint/research_key
        # stay in the config schema (Go daemon still reads them) but are no
        # longer reachable via Settings -- "Web research" below only offers
        # off|ddg now (no more research=api option). Daemon-side fallback
        # logic removal is a separate step (Go source, v1.2) after this UI
        # pass is confirmed working.
        $kv{research_endpoint} = '';
        $kv{research_key}      = '';
        $kv{fallback}          = 'off';
        $kv{log}               = ai_trim($in{'cfg_log'} // 'on');
        $kv{ssrf_allow_private}= ai_trim($in{'cfg_ssrf_allow_private'} // 'no');
        # cs_rc_26.09.02_07 (Gea: ".189 hat proxy ohne api-key, erhalte
        # aber access denied als inhouse provider"): root cause is the
        # SSRF guard (this same ssrf_allow_private flag, default "no") in
        # BOTH this Perl fallback (ai_provider_call, _ai_safe_url) and the
        # live cs-aihelp Go daemon (provider.go/ssrf.go) -- it rejects ANY
        # private-LAN endpoint (192.168.x.x, 10.x.x.x, 172.16-31.x.x) with
        # "endpoint not allowed (SSRF guard)", which is exactly what
        # "Inhouse Provider" always points at by design. Nothing on this
        # page connected that rejection to the unrelated-looking "SSRF
        # private EP" toggle further down -- so it read as "access
        # denied" for no visible reason. KISS: if a submitted endpoint is
        # itself a private-LAN address, auto-enable ssrf_allow_private
        # instead of requiring the user to discover and flip a separate
        # field to use the one preset that's private-LAN by design. Loop-
        # back (127.0.0.1) is unaffected -- it was already always allowed.
        my $is_private_ep = sub {
            my ($ep) = @_;
            return ($ep =~ m{^https?://(?:10\.|172\.(?:1[6-9]|2\d|3[01])\.|192\.168\.)}i) ? 1 : 0;
        };
        if ($is_private_ep->($kv{endpoint}) || $is_private_ep->($kv{endpoint2}) || $is_private_ep->($kv{endpoint3})) {
            $kv{ssrf_allow_private} = 'yes';
        }
        my $rl = ai_trim($in{'cfg_rate_limit'} // '60');
        $kv{rate_limit}        = ($rl =~ /^\d+$/ && $rl >= 0) ? $rl : '60';
        my $mc = ai_trim($in{'cfg_max_context'} // '');
        $kv{max_context} = ($mc =~ /^\d+$/ && $mc > 0) ? $mc : '8000';
        # cs_26.08.26_2 (Gea: "provider preset+endpoint+api speichern, dann
        # waer der bei providerwechsel direkt verfuegbar"): if a NEW key was
        # typed, remember it for this endpoint in the separate (never-shared)
        # cs-aihelp-provider-keys.txt; if the field was left empty, first try
        # to restore a previously-saved key for the (possibly just-changed,
        # e.g. via preset) endpoint before falling back to "keep whatever was
        # already configured" (the old, endpoint-agnostic behavior).
        my $preset_name_for = sub {
            my ($endpoint) = @_;
            for my $p (@{ ai_provider_presets() }) {
                return $p->{name} if $p->{endpoint} eq $endpoint;
            }
            return '';
        };
        if ($kv{api_key} ne '') {
            ai_provider_key_save($kv{endpoint}, $preset_name_for->($kv{endpoint}), $kv{api_key});
        } else {
            my $saved = ai_provider_key_lookup($kv{endpoint});
            $kv{api_key} = ($saved ne '') ? $saved : ($aicfg{api_key} // '');
        }
        if ($kv{api_key2} ne '') {
            ai_provider_key_save($kv{endpoint2}, $preset_name_for->($kv{endpoint2}), $kv{api_key2});
        } else {
            my $saved2 = ai_provider_key_lookup($kv{endpoint2});
            $kv{api_key2} = ($saved2 ne '') ? $saved2 : ($aicfg{api_key2} // '');
        }
        if ($kv{api_key3} ne '') {
            ai_provider_key_save($kv{endpoint3}, $preset_name_for->($kv{endpoint3}), $kv{api_key3});
        } else {
            my $saved3 = ai_provider_key_lookup($kv{endpoint3});
            $kv{api_key3} = ($saved3 ne '') ? $saved3 : ($aicfg{api_key3} // '');
        }
        $kv{openrouter_key} = $aicfg{openrouter_key} if $kv{openrouter_key} eq '';

        my $ok = ai_cfg_write(%kv);
        # cs_26.08.26_10 (Gea: "was ist smb? -- reagiert immer noch nicht
        # (deepseek, mode 2)") -- ai_cfg_write() only rewrites the file; the
        # already-running daemon kept using its in-memory config from when
        # it started (confirmed live: still connected to Ollama minutes
        # after switching to OpenRouter/DeepSeek here). Tell it to pick up
        # the new file immediately instead of requiring a manual daemon
        # Stop/Start. Best-effort: a save is still reported as successful
        # even if the daemon is currently down (it'll read the new config
        # whenever it next starts) or the reload call itself fails.
        my $reloaded = $ok ? ai_daemon_reload() : 0;
        print (($ok
            ? "<div style='color:#060;background:#dfd;border:1px solid #6a6;border-radius:4px;padding:6px 10px;display:inline-block'>"
                . ai_txt('ai_saved', 'AI Helpdesk settings saved.')
                . ($reloaded ? '' : ' ' . ai_txt('ai_reload_failed', '(daemon not reachable -- restart it manually via Stop/Start above to apply)'))
                . "</div>"
            : "<div style='color:#a00;background:#fee;border:1px solid #faa;border-radius:4px;padding:6px 10px;display:inline-block'>"
                . ai_txt('ai_save_failed', 'Error writing config file') . " " . ai_esc(ai_cfg_path()) . "</div>")
            . "<br><br>\n");
        %aicfg = ai_cfg_read();
        print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 1500);</script>\n";
        &log_end;
        return;
    }

    # ------------------------------------------------------------ status
    my $mode_html = { off      => "<span style='color:#888'>off</span>",
                      free     => "<span style='color:darkgreen'><b>free</b></span> (no key, works out of the box)",
                      provider => "<span style='color:#234'><b>provider</b></span>" }->{ $aicfg{mode} // 'off' }
                  // "<span style='color:#888'>" . ai_esc($aicfg{mode} // 'off') . "</span>";
    my $resolved = ai_resolve(%aicfg);
    my $ep_html  = $resolved ? "<span style='font-family:monospace;font-size:12px'>" . ai_esc($resolved->{endpoint} // '') . "</span>"
                            : '<i>no endpoint (off)</i>';
    my $listen_html = "<span style='font-family:monospace;font-size:12px'>" . ai_esc(ai_trim($aicfg{listen} // '127.0.0.1:45555')) . "</span>";

    # daemon binary status (cs-aihelp is NOT bundled; downloaded via
    # About > CS Tools Download -- start/stop happens here).
    my ($d_bin, $d_ver) = ai_daemon_status();
    my $daemon_html;
    if ($d_bin) {
        my $daemon_form = sub {
            my ($cmd, $label) = @_;
            return "<form method='post' action='/cgi-bin/admin.pl' style='display:inline'>"
                . "<input type='hidden' name='member' value=\"" . ai_esc($in{'member'}) . "\">"
                . "<input type='hidden' name='id' value=\"" . ai_esc($in{'id'}) . "\">"
                . "<input type='hidden' name='l1' value=\"" . ai_esc($in{'l1'}) . "\">"
                . "<input type='hidden' name='l2' value=\"" . ai_esc($in{'l2'}) . "\">"
                . "<input type='hidden' name='l3' value=\"" . ai_esc($in{'l3'}) . "\">"
                . "<input type='hidden' name='action' value=\"" . ai_esc($in{'action'}) . "\">"
                . "<input type='hidden' name='daemon' value=\"" . ai_esc($cmd) . "\">"
                . "<input type='submit' value=\"" . ai_esc($label) . "\"></form>";
        };
        $daemon_html = "<span style='color:darkgreen'><b>installed</b></span> " . ai_esc($d_ver)
            . " &nbsp; " . $daemon_form->('start', 'Start') . ' ' . $daemon_form->('stop', 'Stop');
    } else {
        # cs_26.08.25: CS Tools Download moved from System to About
        my $cs_tools_link = "/cgi-bin/admin.pl?id=" . ai_esc($in{'id'}) . "&amp;member=" . ai_esc($member || '')
            . "&amp;l1=00_about&amp;l2=08_cs_tools_download";
        print "<div style='color:#a00;background:#fee;border:1px solid #faa;border-radius:4px;padding:6px 10px;display:inline-block'>"
            . "cs-aihelp daemon not installed -- please download CS tools first: "
            . "<a href=\"$cs_tools_link\"><b>About &gt; CS Tools Download</b></a></div><br><br>\n";
        $daemon_html = "<span style='color:#a00'><b>not installed</b></span> (see About &gt; CS Tools Download)";
    }

    # ---- risk warning: exec (D2) + web research active at the same time ----
    # Web research / live tool-use results are fed to the model as untrusted
    # DATA; if exec_access != ro the model can turn its own answer into a
    # proposed command. Combining both raises the prompt-injection blast
    # radius noticeably, especially with exec_mode=auto (no human review).
    my $exa = ai_trim($aicfg{exec_access} // 'ro');
    my $res = ai_trim($aicfg{research}    // 'ddg');
    if ($exa ne 'ro' && $res ne 'off') {
        my $em = ai_trim($aicfg{exec_mode} // 'confirm');
        print "<div style='color:#7a5b00;background:#fff6df;border:1px solid #e0c060;border-radius:4px;padding:6px 10px;display:inline-block;max-width:780px'>"
            . "<b>Warning:</b> Exec access (<code>exec_access=$exa</code>) and web research (<code>research=$res</code>) "
            . "are both active. Search results / live state reach the model as untrusted data; if the model turns that "
            . "into a proposed command, it is executed" . ($em eq 'auto' ? " <b>without confirmation (exec_mode=auto)</b>" : " after your \"" . ai_esc($em) . "\" confirmation") . ". "
            . "Consider <code>research=off</code> while <code>exec_access=exec/console</code>, or keep <code>exec_mode=confirm</code>."
            . "</div><br><br>\n";
    }

    # cs_rc_26.09.22.NN (Gea: "wird bei aihelpdesk geprueft ob >=1.2.7?"):
    # exec_access=console on a Windows member silently never executed the
    # AI's proposed commands before v1.2.7 (ConPTY line-ending bug in
    # console.go's execCommand() -- see the cs-aihelp CHANGELOG.md). Nothing
    # warned about this; a member that simply never re-ran CS Tools Download
    # would hit the exact same silent-failure saga again. $d_ver is already
    # fetched above (ai_daemon_status()) for the "installed" daemon row.
    if ($exa eq 'console' && !ai_console_exec_version_ok($d_ver)) {
        my $cs_tools_link = "/cgi-bin/admin.pl?id=" . ai_esc($in{'id'}) . "&amp;member=" . ai_esc($member || '')
            . "&amp;l1=00_about&amp;l2=08_cs_tools_download";
        print "<div style='color:#a00;background:#fee;border:1px solid #faa;border-radius:4px;padding:6px 10px;display:inline-block;max-width:780px'>"
            . "<b>Update required:</b> <code>exec_access=console</code> needs cs-aihelp &ge; 1.2.7 (installed: "
            . ai_esc($d_ver || '?') . "). Versions before 1.2.7 have a Windows console-exec bug (ConPTY "
            . "line-ending) where the AI's proposed commands never actually execute -- silently, with no error. "
            . "Please update: <a href=\"$cs_tools_link\"><b>About &gt; CS Tools Download</b></a>."
            . "</div><br><br>\n";
    }

    # ---- hand-rolled 100%-width tables (list2table's first width segment
    # doubles as the outer <table> width AND a column width, which makes a
    # true 100% layout unreliable -- same pattern already used successfully
    # in _lib/tools/CS_Tools_Download/action.pl) ----
    my $tbl_open  = "<table width='100%' style='border-collapse:collapse;border:1px solid #ccc'>\n";
    my $tbl_close = "</table>\n";
    my $row2 = sub {
        my ($label, $val) = @_;
        return "<tr><td style='padding:4px 8px;width:200px;vertical-align:top'><b>$label</b></td>"
             . "<td style='padding:4px 8px'>$val</td></tr>\n";
    };
    # gray, full-width header row inside each table (structures the page --
    # 5 sections total: Local AI, CS-AI Helpdesk status, then general /
    # Provider1 / Provider2 config tables further down).
    my $hdr_row = sub {
        my ($title) = @_;
        return "<tr><td colspan='2' style='background:#e0e0e0;padding:6px 8px;font-weight:bold;border-bottom:1px solid #ccc'>$title</td></tr>\n";
    };

    # ---- Local AI (Ollama/Llama-cpp) status/start/stop/options/model
    # selection moved to System > Services > AI Local Setup, cs_rc_26.09.02_02
    # (Gea: "lokale AI Einstellungen stecken im Helpdesk Menu, gehoeren da
    # nicht hin, genau wie die model downloads in cs tools"). ----
    print $tbl_open;
    print $hdr_row->('Local AI (Ollama / Llama-cpp)');
    print $row2->('Moved', "Service status, start/stop, options (incl. autostart) and model "
        . "selection are now under <b>System &gt; Services &gt; AI Local Setup</b>.");
    print $tbl_close;
    print "<br>\n";

    # ---- table 2: CS-AI Daemon (the napp-it service) -- daemon status
    # (running/stopped, probed live via ai_daemon_running()) shown before
    # the Start/Stop buttons, not just "installed" (binary-on-disk check).
    my $daemon_status_html = $d_bin
        ? (ai_daemon_running()
            ? "<span style='color:darkgreen'><b>running</b></span> &nbsp; "
            : "<span style='color:#a00'><b>stopped</b></span> &nbsp; ")
        : '';
    print $tbl_open;
    print $hdr_row->('CS-AI Daemon');
    print $row2->('Daemon', $daemon_status_html . $daemon_html);
    print $row2->('Config', ai_esc(ai_cfg_path()));
    print $row2->('Mode', $mode_html);
    print $row2->('AI endpoint', $ep_html);
    print $row2->('Daemon listen', $listen_html);
    print $tbl_close;
    print "<br>\n";

    # --------------------------------------------------------------- form
    my $sel = sub {
        my ($name, $cur, @opts) = @_;
        my $h = "<select name='$name' id='$name' style='width:200px'>";
        for my $o (@opts) {
            $h .= "<option value='$o'" . (($cur eq $o) ? " selected" : "") . ">$o</option>";
        }
        return $h . "</select>";
    };
    my $desc = sub {
        return "<span style='color:#888;font-size:11px'>" . $_[0] . "</span>";
    };

    print "<form method='post' action='/cgi-bin/admin.pl'>";
    print "<input type='hidden' name='member' value=\"" . ai_esc($in{'member'}) . "\">\n";
    print "<input type='hidden' name='id' value=\"" . ai_esc($in{'id'}) . "\">\n";
    print "<input type='hidden' name='l1' value=\"" . ai_esc($in{'l1'}) . "\">\n";
    print "<input type='hidden' name='l2' value=\"" . ai_esc($in{'l2'}) . "\">\n";
    print "<input type='hidden' name='l3' value=\"" . ai_esc($in{'l3'}) . "\">\n";
    print "<input type='hidden' name='action' value=\"" . ai_esc($in{'action'}) . "\">\n";
    print "<input type='hidden' name='answered' value='1'>\n";

    # ---- unified Provider select (slot 1 + slot 2) ------------------------
    # cs_26.08.26_3 (Gea KISS redesign): "Provider preset" + "Mode 1" +
    # "Provider" + "Endpoint" collapse into ONE select per slot -- picking a
    # preset IS the provider choice now (protocol+endpoint come straight
    # from _cfg/cs-aihelp-providers.txt, no manual URL entry anywhere).
    # "Free model" / "OpenRouter key" / "OpenRouter model" are gone --
    # "Ollama (local)" is just a normal, keyless preset entry now. "Model"
    # is a live <select> fetched from the provider's own /models API
    # (get_async.pl area=ai subarea=models -> ai_list_provider_models() in
    # aihelplib.pl) instead of a free-text field, showing "api not
    # accepted" when the key/endpoint doesn't work. Presets with an
    # already-saved key are sorted first and marked, so re-picking a
    # previously-configured provider needs zero retyping.
    my $presets = ai_provider_presets();
    my $key_saved_for = sub {
        my ($ep) = @_;
        return ($ep ne '' && ai_provider_key_lookup($ep) ne '') ? 1 : 0;
    };
    my $preset_by_endpoint = sub {
        my ($ep) = @_;
        return undef unless $ep ne '';
        for my $p (@$presets) { return $p if $p->{endpoint} eq $ep; }
        return undef;
    };
    # cs_rc_26.09.02_06 (Gea: "wenn ich inhouse provider in helpdesk
    # setting waehle, fehlt die option die ip anzugeben"): "Inhouse
    # Provider"'s endpoint is a fixed IP:port baked into
    # _cfg/cs-aihelp-providers.txt (by design -- see the comment block in
    # that file, cs_rc_26.09.01_09/_10) with NO field in this form to
    # override it; the only way to point at a different member's cs-proxy
    # was to hand-edit that txt file. $looks_inhouse recognizes any stored
    # endpoint shaped like the Inhouse Provider preset (an IP/localhost
    # host, path /v1/chat/completions) even when its host:port doesn't
    # match the preset's literal default -- this lets provider_block()
    # below still select the "Inhouse Provider" option (instead of falling
    # back to unmatched/off) AND expose the host:port as an editable field.
    my $inhouse_preset = undef;
    for my $p (@$presets) { if ($p->{name} eq 'Inhouse Provider (OpenAI compat)') { $inhouse_preset = $p; last; } }
    my $looks_inhouse = sub {
        my ($ep) = @_;
        return ($ep =~ m{^https?://((?:\d{1,3}\.){3}\d{1,3}|localhost)(?::\d+)?/v1/chat/completions$}i) ? 1 : 0;
    };
    my $hostport_of = sub {
        my ($ep) = @_;
        my ($hp) = ($ep =~ m{^https?://([^/]+)/});
        return $hp // '';
    };
    # cs_26.08.26_3 fix (found via test harness, live config
    # mode=provider/provider=ollama/endpoint='' on this box): a stored
    # endpoint of '' means "use ai_resolve()'s per-protocol default", NOT
    # "no endpoint" -- matching raw endpoint='' against the preset list
    # always missed, silently pre-selecting "off" for an actually-working
    # config. Mirror ai_resolve()'s own %default_ep (only openai/anthropic/
    # ollama/openrouter have one -- any other provider value with an empty
    # endpoint was never resolvable before this redesign either) so the
    # pre-select reflects what's ACTUALLY in effect, not just what's
    # literally stored.
    my %legacy_default_ep = (
        openai     => 'https://api.openai.com/v1/chat/completions',
        anthropic  => 'https://api.anthropic.com/v1/messages',
        ollama     => 'http://127.0.0.1:11434/api/chat',
        openrouter => 'https://openrouter.ai/api/v1/chat/completions',
    );

    # returns ($select_html_incl_hidden_fields, $key_row_html, $model_select_html)
    my $provider_block = sub {
        my ($slot, $cur_mode, $cur_provider, $cur_endpoint, $cur_model) = @_;
        my $sfx = ($slot == 3) ? '3' : (($slot == 2) ? '2' : '');
        my $effective_endpoint = ($cur_endpoint ne '') ? $cur_endpoint : ($legacy_default_ep{$cur_provider} // '');
        my $cur_preset = $preset_by_endpoint->($effective_endpoint);
        # cs_rc_26.09.02_06: a custom (hand-edited or IP-field-edited)
        # Inhouse Provider endpoint won't match the preset's literal
        # default endpoint string, so $cur_preset above stays undef for
        # it -- recognize it by shape instead so it still shows as
        # "Inhouse Provider" (not "off") and keeps its actual IP.
        my $is_inhouse_custom = (!$cur_preset && $cur_mode eq 'provider' && $inhouse_preset && $looks_inhouse->($effective_endpoint)) ? 1 : 0;
        my $cur_val = 'off';
        if    ($slot == 2 && $cur_mode eq '')          { $cur_val = ''; }
        elsif ($cur_mode eq 'provider' && $cur_preset) { $cur_val = $cur_preset->{name}; }
        elsif ($is_inhouse_custom)                     { $cur_val = 'Inhouse Provider (OpenAI compat)'; }
        # mode=free or an unmatched custom endpoint from before this redesign
        # falls back to "off" in the new select -- nothing sensible to
        # preselect; pick a preset here to move on.

        my @sorted = sort { $key_saved_for->($b->{endpoint}) <=> $key_saved_for->($a->{endpoint}) } @$presets;

        my $h = "<select name='cfg_choice$slot' id='cfg_choice$slot' onchange='csAiProviderChange($slot)' style='width:100%'>";
        if ($slot == 2) {
            $h .= "<option value=''" . ($cur_val eq '' ? ' selected' : '') . ">(use slot 1)</option>";
        }
        $h .= "<option value='off'" . ($cur_val eq 'off' ? ' selected' : '') . ">off</option>";
        for my $p (@sorted) {
            my $mark = $key_saved_for->($p->{endpoint}) ? '[key saved] ' : '';
            $h .= "<option value='" . ai_esc($p->{name}) . "'"
                . " data-protocol='" . ai_esc($p->{protocol}) . "'"
                . " data-endpoint='" . ai_esc($p->{endpoint}) . "'"
                . " data-keysaved='" . ($key_saved_for->($p->{endpoint}) ? '1' : '0') . "'"
                . (($cur_val eq $p->{name}) ? ' selected' : '')
                . ">" . ai_esc($mark . $p->{name}) . "</option>";
        }
        $h .= "</select>";

        # hidden fields the form actually submits -- key names unchanged
        # from before this redesign, so the Save block above needed no edits.
        my $h_mode     = ($cur_val eq '') ? '' : ($cur_val eq 'off' ? 'off' : 'provider');
        my $h_provider = $cur_preset ? $cur_preset->{protocol} : ($cur_provider || 'openai');
        # cs_26.08.26_3: use the PRESET's endpoint (always explicit), not the
        # possibly-empty raw stored value -- a blank endpoint used to mean
        # "ai_resolve() picks a per-protocol default"; going forward every
        # save writes the real URL explicitly (KISS: no more implicit
        # provider-default resolution to reason about).
        my $h_endpoint = ($cur_val eq '' || $cur_val eq 'off') ? '' : ($cur_preset ? $cur_preset->{endpoint} : $cur_endpoint);
        $h .= "<input type='hidden' name='cfg_mode$sfx' id='cfg_mode$sfx' value=\"" . ai_esc($h_mode) . "\">";
        $h .= "<input type='hidden' name='cfg_provider$sfx' id='cfg_provider$sfx' value=\"" . ai_esc($h_provider) . "\">";
        $h .= "<input type='hidden' name='cfg_endpoint$sfx' id='cfg_endpoint$sfx' value=\"" . ai_esc($h_endpoint) . "\">";

        # cs_26.08.26_4 (Gea: Popup statt sichtbarem Passwort-Feld) -- the
        # form never shows or edits the key inline. It shows only "accepted"
        # / "unset" (from ai_provider_key_lookup, same source as the preset's
        # "[key saved]" marker) plus a button that opens a small popup; the
        # popup writes into this hidden field on Save, which the existing
        # Save block below already reads (empty=keep-current, unchanged).
        my $show_key = ($cur_val ne '' && $cur_val ne 'off' && (!$cur_preset || $cur_preset->{protocol} ne 'ollama'));
        my $key_saved_now = (ai_provider_key_lookup($h_endpoint) ne '');
        my $key_html = "<div id='cfg_keyrow$slot' style='" . ($show_key ? '' : 'display:none;') . "margin-top:4px'>"
            . "<input type='hidden' id='cfg_api_key_input$slot' name='cfg_api_key$sfx' value=\"\">"
            . "<span id='cfg_key_status$slot' style='" . ($key_saved_now ? 'color:#060' : 'color:#888') . "'>"
            . ($key_saved_now ? 'accepted' : 'unset') . "</span> &nbsp;"
            . "<button type='button' onclick='csAiKeyPopupOpen($slot)'>change key</button>"
            . $desc->("stored separately in cs-aihelp-provider-keys.txt, never shown here -- "
                . "saved for THIS endpoint immediately, but the AI Helpdesk daemon only reads "
                . "the Settings below \"Save\" button, so click Save once to make it active")
            . "</div>";

        # cs_rc_26.09.02_06 (Gea: "wenn ich inhouse provider in helpdesk
        # setting waehle, fehlt die option die ip anzugeben"): visible,
        # editable "IP:Port" field for the "Inhouse Provider" preset only
        # -- every other preset keeps its endpoint hidden/fixed (KISS,
        # cs_26.08.26_3), but Inhouse Provider's whole point is pointing at
        # a member you choose, so its host can't reasonably stay baked in.
        # Editing this field rewrites the hidden cfg_endpoint$sfx directly
        # (see oninput below and csAiProviderChange's inhouse branch) --
        # no new field is submitted, so the existing Save handler needs no
        # changes at all.
        my $show_inhouse_ip = ($cur_val eq 'Inhouse Provider (OpenAI compat)') ? 1 : 0;
        my $inhouse_hostport = $is_inhouse_custom ? $hostport_of->($h_endpoint)
                              : ($inhouse_preset ? $hostport_of->($inhouse_preset->{endpoint}) : '');
        # cs_rc_26.09.02_12 (Gea: "statt auswahl http/https + port lediglich
        # ein text eingabefeld anbieten, dahinter eg https://ip:8443"): the
        # separate protocol-select + bare-IP:Port field from cs_rc_26.09.02_08
        # is replaced by ONE plain text field holding the full scheme+host
        # (e.g. "https://192.168.2.189:8443") -- less UI, and copy/paste
        # from a browser address bar or cs-proxy's own status page works
        # directly instead of having to split it into two pieces first.
        # "check" still reuses the EXISTING live validation path
        # (csAiFetchModels -> get_async.pl area=ai subarea=models), the
        # same one that already drives the Model dropdown and the
        # accepted/refused key status.
        my $inhouse_proto = $is_inhouse_custom ? (($h_endpoint =~ m{^(https?)://}i)[0] // 'http') : 'http';
        my $inhouse_baseurl = ($inhouse_hostport ne '') ? "$inhouse_proto://$inhouse_hostport" : '';
        my $inhouse_ip_html = "<div id='cfg_inhousehost$slot' style='" . ($show_inhouse_ip ? '' : 'display:none;') . "margin-top:4px'>"
            . "<input type='text' id='cfg_inhouse_url$slot' value=\"" . ai_esc($inhouse_baseurl) . "\" placeholder='https://ip:8443' style='width:220px'"
            . " onchange='csAiInhouseUpdate($slot)'> "
            . "<button type='button' onclick='csAiInhouseUpdate($slot)'>check</button>"
            . $desc->("the member (or this frontend) running cs-proxy's AI edge, e.g. https://ip:8443 -- http = "
                . "ai_listen_http (default port 8081), https = ai_listen_https (default port 8443, self-signed cert "
                . "accepted). \"check\" saves nothing yet, it only tests reachability + key (same check as the Model "
                . "list below) -- click \"Save AI settings\" at the bottom to make the change permanent.")
            . "</div>";
        $key_html .= $inhouse_ip_html;

        my $model_html = "<select name='cfg_model$sfx' id='cfg_model_select$slot' data-current=\"" . ai_esc($cur_model) . "\" style='width:100%'>";
        $model_html .= ($cur_model ne '')
            ? "<option value='" . ai_esc($cur_model) . "' selected>" . ai_esc($cur_model) . "</option>"
            : "<option value=''>-- select a provider --</option>";
        $model_html .= "</select>" . $desc->("populated live from the provider's own model list; shows \"api not accepted\" on a bad/missing key");

        return ($h, $key_html, $model_html, $h_provider, $h_endpoint);
    };

    my ($prov1_sel, $prov1_key, $prov1_model, $prov1_proto, $prov1_ep) =
        $provider_block->(1, $aicfg{mode} // 'free', $aicfg{provider} // 'openai', $aicfg{endpoint} // '', $aicfg{model} // '');
    my ($prov2_sel, $prov2_key, $prov2_model, $prov2_proto, $prov2_ep) =
        $provider_block->(2, $aicfg{mode2} // '', $aicfg{provider2} // 'openai', $aicfg{endpoint2} // '', $aicfg{model2} // '');
    # Provider3 = vision provider for the Media Indexer job (cs-imageindex),
    # full Provider2-style block (preset list + key popup + live model list).
    my ($prov3_sel, $prov3_key, $prov3_model, $prov3_proto, $prov3_ep) =
        $provider_block->(3, $aicfg{mode3} // '', $aicfg{provider3} // 'openai', $aicfg{endpoint3} // '', $aicfg{model3} // '');

    print "<script>\n";
    print "var CsAi = {id:'" . ai_esc($in{'id'}) . "', mem:'" . ai_esc($in{'member'}) . "'};\n";
    print "function csAiProviderChange(slot){\n";
    print "  var sel=document.getElementById('cfg_choice'+slot); var o=sel.options[sel.selectedIndex];\n";
    print "  var val=sel.value; var proto=o.getAttribute('data-protocol')||''; var ep=o.getAttribute('data-endpoint')||'';\n";
    print "  var keysaved=o.getAttribute('data-keysaved')==='1';\n";
    print "  var sfx=(slot===3)?'3':((slot===2)?'2':'');\n";
    print "  var mf=document.getElementById('cfg_mode'+sfx), pf=document.getElementById('cfg_provider'+sfx), ef=document.getElementById('cfg_endpoint'+sfx);\n";
    print "  if(val===''){ if(mf)mf.value=''; if(pf)pf.value=''; if(ef)ef.value=''; }\n";
    print "  else if(val==='off'){ if(mf)mf.value='off'; if(pf)pf.value=''; if(ef)ef.value=''; }\n";
    print "  else { if(mf)mf.value='provider'; if(pf)pf.value=proto; if(ef)ef.value=ep; }\n";
    print "  var kr=document.getElementById('cfg_keyrow'+slot);\n";
    print "  if(kr) kr.style.display=(val===''||val==='off'||proto==='ollama')?'none':'';\n";
    print "  var ihr=document.getElementById('cfg_inhousehost'+slot);\n";
    print "  if(ihr){\n";
    print "    var isInhouse=(val==='Inhouse Provider (OpenAI compat)');\n";
    print "    ihr.style.display=isInhouse?'':'none';\n";
    # picking the preset fresh -> reset the visible URL field to the preset's own default scheme+host
    print "    if(isInhouse){\n";
    print "      var ihu=document.getElementById('cfg_inhouse_url'+slot);\n";
    print "      var m=ep.match(/^(https?):\\/\\/([^\\/]+)\\//);\n";
    print "      if(m && ihu){ ihu.value=m[1]+'://'+m[2]; }\n";
    print "    }\n";
    print "  }\n";
    print "  var kf=document.getElementById('cfg_api_key_input'+slot); if(kf) kf.value='';\n";
    print "  var st=document.getElementById('cfg_key_status'+slot);\n";
    print "  if(st){ st.textContent=keysaved?'accepted':'unset'; st.style.color=keysaved?'#060':'#888'; }\n";
    print "  var ms0=document.getElementById('cfg_model_select'+slot); if(ms0) ms0.setAttribute('data-current','');\n";
    print "  csAiFetchModels(slot, proto, ep);\n";
    print "}\n";
    # cs_rc_26.09.02_12: rebuild the hidden endpoint from the single
    # scheme+host text field, then run the SAME live check the Model
    # dropdown already uses (accepted/refused status, populated model
    # list on success) -- "check" without a page reload or a new popup.
    print "function csAiInhouseUpdate(slot){\n";
    print "  var sfx=(slot===3)?'3':((slot===2)?'2':'');\n";
    print "  var ihu=document.getElementById('cfg_inhouse_url'+slot);\n";
    print "  var ef=document.getElementById('cfg_endpoint'+sfx); if(!ihu||!ef) return;\n";
    print "  var base=ihu.value.trim().replace(/\\/+\$/,'');\n";
    print "  if(!/^https?:\\/\\//i.test(base)) base='http://'+base;\n";
    print "  var ep=base+'/v1/chat/completions';\n";
    print "  ef.value=ep;\n";
    print "  var ms0=document.getElementById('cfg_model_select'+slot); if(ms0) ms0.setAttribute('data-current','');\n";
    print "  csAiFetchModels(slot, 'openai', ep);\n";
    print "}\n";
    print "var csAiKeyPopupSlot=null;\n";
    print "function csAiKeyPopupOpen(slot){\n";
    print "  csAiKeyPopupSlot=slot;\n";
    print "  var st=document.getElementById('cfg_key_status'+slot); var saved=st&&st.textContent==='accepted';\n";
    print "  document.getElementById('cfgKeyPopupStatus').textContent=saved\n";
    print "    ?'A key is currently saved for this endpoint. Leave empty and Save to keep it, or enter a new one to replace it.'\n";
    print "    :'No key saved yet for this endpoint.';\n";
    print "  document.getElementById('cfgKeyPopupInput').value='';\n";
    print "  document.getElementById('cfgKeyPopupOverlay').style.display='block';\n";
    print "}\n";
    print "function csAiKeyPopupCancel(){\n";
    print "  document.getElementById('cfgKeyPopupOverlay').style.display='none'; csAiKeyPopupSlot=null;\n";
    print "}\n";
    print "function csAiKeyPopupSave(){\n";
    print "  var slot=csAiKeyPopupSlot; if(!slot) return;\n";
    print "  var val=document.getElementById('cfgKeyPopupInput').value;\n";
    print "  var sfx=(slot===3)?'3':((slot===2)?'2':''); var pf=document.getElementById('cfg_provider'+sfx), ef=document.getElementById('cfg_endpoint'+sfx);\n";
    print "  if(val){\n";
    print "    var kf=document.getElementById('cfg_api_key_input'+slot); if(kf) kf.value=val;\n";
    print "    var st=document.getElementById('cfg_key_status'+slot);\n";
    print "    if(st){ st.textContent='checking...'; st.style.color='#888'; }\n";
    # cs_26.08.26_6 (Gea: "der key sollte per provider gemerkt werden so
    # dass man einfach umschalten kann ohne key erneut einzugeben") --
    # persist the key immediately (area=ai subarea=savekey) instead of
    # waiting for the whole Settings form to be submitted, so switching
    # providers a few times before hitting the page's own Save button
    # still finds the key on the way back. Also mark the currently
    # selected <option> as key-saved so an immediate switch-away-and-back
    # (before the live fetch below even resolves) already shows "accepted"
    # via the optimistic path in csAiProviderChange.
    print "    var sel=document.getElementById('cfg_choice'+slot); var name=sel?sel.value:'';\n";
    print "    if(sel) sel.options[sel.selectedIndex].setAttribute('data-keysaved','1');\n";
    print "    if(ef && ef.value){\n";
    print "      fetch('/cgi-bin/get_async.pl',{method:'POST',headers:{'Content-Type':'application/json'},\n";
    print "        body:JSON.stringify({id:CsAi.id, member:CsAi.mem, area:'ai', subarea:'savekey',\n";
    print "          endpoint:ef.value, name:name, api_key:val, cache:0})\n";
    print "      }).catch(function(){});\n";
    print "    }\n";
    print "  }\n";
    print "  document.getElementById('cfgKeyPopupOverlay').style.display='none';\n";
    print "  if(pf && ef && ef.value) csAiFetchModels(slot, pf.value, ef.value);\n";
    print "  csAiKeyPopupSlot=null;\n";
    print "}\n";
    print "function csAiFetchModels(slot, proto, ep){\n";
    print "  var ms=document.getElementById('cfg_model_select'+slot); if(!ms) return;\n";
    print "  if(!ep||!proto){ ms.innerHTML=\"<option value=''>-- select a provider --</option>\"; return; }\n";
    print "  ms.innerHTML=\"<option value=''>loading...</option>\";\n";
    print "  var kf=document.getElementById('cfg_api_key_input'+slot);\n";
    print "  fetch('/cgi-bin/get_async.pl',{method:'POST',headers:{'Content-Type':'application/json'},\n";
    print "    body:JSON.stringify({id:CsAi.id, member:CsAi.mem, area:'ai', subarea:'models',\n";
    print "      protocol:proto, endpoint:ep, api_key:(kf?kf.value:''), cache:0})\n";
    print "  }).then(function(r){return r.json();}).then(function(j){\n";
    print "    ms.innerHTML='';\n";
    print "    var cur=ms.getAttribute('data-current')||'';\n";
    print "    var ok = j.ok && j.detail && j.detail.models && j.detail.models.length;\n";
    print "    if(ok){\n";
    print "      j.detail.models.forEach(function(m){ var o=document.createElement('option'); o.value=m; o.textContent=m+((j.detail.vision&&j.detail.vision[m])?' (vision)':''); if(m===cur) o.selected=true; ms.appendChild(o); });\n";
    print "    } else {\n";
    print "      var o=document.createElement('option'); o.value=cur; o.textContent=(j.text||'api not accepted')+(cur?' ('+cur+' kept)':''); o.selected=true; ms.appendChild(o);\n";
    print "    }\n";
    print "    var st=document.getElementById('cfg_key_status'+slot);\n";
    print "    if(st && proto!=='ollama'){\n";
    print "      if(ok){ st.textContent='accepted'; st.style.color='#060'; }\n";
    print "      else if(j.text==='no key configured'){ st.textContent='unset'; st.style.color='#888'; }\n";
    print "      else { st.textContent='refused'; st.style.color='#a00'; }\n";
    print "    }\n";
    print "  }).catch(function(){\n";
    print "    var cur=ms.getAttribute('data-current')||'';\n";
    print "    ms.innerHTML=\"<option value='\"+cur+\"' selected>network error\"+(cur?' ('+cur+' kept)':'')+\"</option>\";\n";
    print "    var st=document.getElementById('cfg_key_status'+slot);\n";
    print "    if(st && proto!=='ollama'){ st.textContent='refused'; st.style.color='#a00'; }\n";
    print "  });\n";
    print "}\n";
    # cs_26.08.26_5 (Gea: "bei Ollama lokal keine Modellauswahl?") -- the
    # Model select only ever populated on an onchange event; a page reload
    # with an already-configured provider (Ollama or cloud) showed just the
    # single stored model value, not the live list, until you re-touched
    # the dropdown. Auto-fetch once on load -- for Ollama this is
    # instant/local; for a cloud provider with a saved key, get_async.pl's
    # _h_ai_models already falls back to the stored key when api_key is sent
    # empty, so this also gives immediate accepted/refused feedback.
    # cs_26.08.30 (Gea: "modelle nur nach provider-wechsel sichtbar"): read
    # protocol/endpoint from the SELECTED PRESET OPTION's data-protocol/
    # data-endpoint -- the exact same source csAiProviderChange() uses on
    # change -- instead of the hidden cfg_* inputs (which can be empty/stale
    # at parse time in some browsers). Run on script parse AND again after
    # window load as a safety retry.
    print "function csAiAutoLoad(){\n";
    print "  function slotFetch(slot){\n";
    print "    var sel=document.getElementById('cfg_choice'+slot); if(!sel) return;\n";
    print "    var o=sel.options[sel.selectedIndex];\n";
    print "    var proto=o?o.getAttribute('data-protocol')||'':''; var ep=o?o.getAttribute('data-endpoint')||'':'';\n";
    print "    if(proto && ep) csAiFetchModels(slot, proto, ep);\n";
    print "  }\n";
    print "  slotFetch(1);\n";
    print "  var m2=document.getElementById('cfg_mode2'); if(m2 && m2.value==='provider') slotFetch(2);\n";
    print "  var m3=document.getElementById('cfg_mode3'); if(m3 && m3.value==='provider') slotFetch(3);\n";
    print "}\n";
    print "csAiAutoLoad();\n";
    print "window.addEventListener('load', function(){ setTimeout(csAiAutoLoad, 300); });\n";
    print "</script>\n";

    # single reusable popup for both provider slots (cs_26.08.26_4)
    print "<div id='cfgKeyPopupOverlay' style='display:none;position:fixed;top:0;left:0;right:0;bottom:0;background:rgba(0,0,0,0.4);z-index:1000'>"
        . "<div style='background:#fff;max-width:400px;margin:100px auto;padding:16px;border-radius:6px;border:1px solid #ccc'>"
        . "<div id='cfgKeyPopupStatus' style='margin-bottom:8px;font-size:12px;color:#888'></div>"
        . "<input type='password' id='cfgKeyPopupInput' style='width:100%' placeholder='new API key' autocomplete='off'>"
        . "<div style='margin-top:12px;text-align:right'>"
        . "<button type='button' onclick='csAiKeyPopupCancel()'>Cancel</button> "
        . "<button type='button' onclick='csAiKeyPopupSave()'>Save key</button>"
        . "</div></div></div>\n";

    my @prov1 = (
        [ 'Provider',    $prov1_sel . $desc->("off | a preset from _cfg/cs-aihelp-providers.txt (edit that file to add/remove presets)") ],
        [ 'API key',     $prov1_key ],
        [ 'Model',       $prov1_model ],
    );
    my @prov2 = (
        [ 'Provider 2',  $prov2_sel . $desc->("(use slot 1) | off | a preset -- optional 2nd provider for the act/exec step") ],
        [ 'API key 2',   $prov2_key ],
        [ 'Model 2',     $prov2_model ],
    );

    # ---- Provider3: vision provider for the Media Indexer job (cs-imageindex) ----
    # cs_26.08.29 (Gea: "keine provider3 settings fuer cs-imageindex") -- the
    # Media Indexer job reads endpoint3/model3/api_key3 (see job-index.pl
    # vision_provider3_cfg). Full Provider2-style block: preset list from
    # _cfg/cs-aihelp-providers.txt, key via the popup / key store, live model
    # list from the endpoint.
    my @prov3 = (
        [ 'Provider 3',  $prov3_sel . $desc->("off | a preset -- vision provider used by the Media Indexer job (cs-imageindex) for scene descriptions") ],
        [ 'API key 3',   $prov3_key ],
        [ 'Model 3',     $prov3_model ],
    );

    # ---- general CS AI Helpdesk options (everything not provider-slot-specific) ----
    my @general = (
        [ 'Daemon autostart',    $sel->('cfg_autostart', $aicfg{autostart} // 'on', qw(on off)) . $desc->("on = Go daemon starts with server.pl") ],
        [ 'Tool use (L1)',       $sel->('cfg_tool_use', $aicfg{tool_use} // 'no', qw(no yes)) . $desc->("yes = read-only system context (hostname, zpool) for AI answers -- not the daemon start") ],
        [ 'Exec access (L2)',    $sel->('cfg_exec_access', $aicfg{exec_access} // 'ro', qw(ro exec console)) . $desc->("ro | exec | console") ],
        [ 'Exec mode (L2)',      $sel->('cfg_exec_mode', $aicfg{exec_mode} // 'confirm', qw(propose confirm auto)) . $desc->("propose | confirm | auto") ],
        [ 'Exec allow (D2)',     "<input type='text' name='cfg_exec_allow' value=\"" . ai_esc($aicfg{exec_allow} // '')
                                 . "\" style='width:100%' placeholder='e.g. zfs,zpool,find,curl,ls,grep'>" . $desc->("comma list of allowed commands; empty = nothing") ],
        [ 'Exec deny (always)',  "<input type='text' name='cfg_exec_deny' value=\"" . ai_esc($aicfg{exec_deny} // 'zfs destroy|zpool destroy|rm -rf|dd |mkfs|format')
                                 . "\" style='width:100%'>" . $desc->("always applied (wins)") ],
        [ 'History',             $sel->('cfg_history', $aicfg{history} // 'month', qw(off today week month 6months all)) . $desc->("off | today | week | month | 6months | all") ],
        [ 'History turns',       "<input type='text' name='cfg_history_turns' value=\"" . ai_esc($aicfg{history_turns} // '10')
                                 . "\" style='width:80px'>" . $desc->("prior turns as context") ],
        [ 'Widget (popup)',      $sel->('cfg_widget', $aicfg{widget} // 'on', qw(on off)) . $desc->("on = popup | off = page only") ],
        [ 'Popup input lines',   "<input type='text' name='cfg_widget_input_lines' value=\"" . ai_esc($aicfg{widget_input_lines} // '1')
                                 . "\" style='width:80px'>" . $desc->("1-10") ],
        [ 'Popup answer height (px)', "<input type='text' name='cfg_widget_answer_height' value=\"" . ai_esc($aicfg{widget_answer_height} // '220')
                                 . "\" style='width:80px'>" . $desc->("px (100-1200)") ],
        [ 'Web research',        $sel->('cfg_research', ((($aicfg{research} // 'ddg') eq 'api') ? 'ddg' : ($aicfg{research} // 'ddg')), qw(off ddg))
                                 . $desc->("off | ddg (DuckDuckGo, no key) -- custom search API removed, see KISS note below") ],
        [ 'Research results',    "<input type='text' name='cfg_research_max' value=\"" . ai_esc($aicfg{research_max} // '5')
                                 . "\" style='width:80px'>" . $desc->("max. results") ],
        [ 'Logging',             $sel->('cfg_log', $aicfg{log} // 'on', qw(on off)) . $desc->("on | off") ],
        [ 'SSRF private EP',     $sel->('cfg_ssrf_allow_private', $aicfg{ssrf_allow_private} // 'no', qw(no yes)) . $desc->("yes | no -- auto-set to \"yes\" on Save whenever any Provider slot's endpoint is itself a private-LAN address (192.168.x.x/10.x.x.x/172.16-31.x.x), e.g. \"Inhouse Provider\" -- you shouldn't normally need to touch this by hand") ],
        [ 'Rate limit (daemon)', "<input type='text' name='cfg_rate_limit' value=\"" . ai_esc($aicfg{rate_limit} // '60')
                                 . "\" style='width:80px'>" . $desc->("req/min (0 = off)") ],
        [ 'Context budget',      "<input type='text' name='cfg_max_context' value=\"" . ai_esc($aicfg{max_context} // '8000')
                                 . "\" style='width:80px'>" . $desc->("chars") ],
    );

    # ---- render: 3 separate, full-width, stacked 2-column tables (general /
    # Provider1 / Provider2) -- the earlier 4-column row-zip (general +
    # Provider1 + Provider2 side by side) was reported as cluttered/unclear,
    # so each section is now its own table, one below the other, like the
    # status tables above.
    my $sect = sub {
        my ($title, $rows) = @_;
        my $h = $tbl_open . $hdr_row->($title);
        for my $r (@$rows) {
            my ($label, $val) = @$r;
            $h .= $row2->($label, $val);
        }
        return $h . $tbl_close . "<br>\n";
    };
    print $sect->('CS-AI Settings', \@general);
    print $sect->('Provider1', \@prov1);
    print $sect->('Provider2', \@prov2);
    print $sect->('Provider3 (Vision / Media Indexer)', \@prov3);
    print "<span style='color:#888;font-size:11px'>Save writes " . ai_esc(ai_cfg_path()) . "</span><br>\n";
    print "<input type='submit' value='Save'></form><br><br>\n";

    # ------------------------------------------- detailed field list (lang)
    # Field labels stay English (Basisregel); the explanatory texts come from
    # system.txt (ai_f_* keys), translated via get_language2.
    my @fields = (
        [ 'Provider',           'ai_f_provider' ],
        [ 'API key',            'ai_f_api_key' ],
        [ 'Model',              'ai_f_model' ],
        [ 'Provider 2',         'ai_f_provider2' ],
        [ 'API key 2',          'ai_f_api_key2' ],
        [ 'Model 2',            'ai_f_model2' ],
        [ 'Provider 3',         'ai_f_provider3' ],
        [ 'API key 3',          'ai_f_api_key3' ],
        [ 'Model 3',            'ai_f_model3' ],
        [ 'Daemon autostart',   'ai_f_autostart' ],
        [ 'Tool use (L1)',      'ai_f_tool_use' ],
        [ 'Exec access (L2)',   'ai_f_exec_access' ],
        [ 'Exec mode (L2)',     'ai_f_exec_mode' ],
        [ 'Exec allow (D2)',    'ai_f_exec_allow' ],
        [ 'Exec deny (always)', 'ai_f_exec_deny' ],
        [ 'History',            'ai_f_history' ],
        [ 'History turns',      'ai_f_history_turns' ],
        [ 'Widget (popup)',     'ai_f_widget' ],
        [ 'Popup input lines',  'ai_f_widget_input_lines' ],
        [ 'Popup answer height','ai_f_widget_answer_height' ],
        [ 'Web research',       'ai_f_research' ],
        [ 'Research results',   'ai_f_research_max' ],
        [ 'Logging',            'ai_f_log' ],
        [ 'SSRF private EP',    'ai_f_ssrf_allow_private' ],
        [ 'Rate limit (daemon)', 'ai_f_rate_limit' ],
        [ 'Context budget',     'ai_f_max_context' ],
    );
    print "<div style='max-width:780px'>\n";
    for my $pair (@fields) {
        my ($label, $key) = @$pair;
        my $t = ai_txt($key, '');
        next if $t eq '';
        print "<b>" . ai_esc($label) . "</b><br>\n";
        print $t . "<br><br>\n";
    }
    print "</div>\n";

    &log_end;
} #/ my_action

1;
