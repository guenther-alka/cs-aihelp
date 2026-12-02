#!
use strict;
use JSON::PP qw(encode_json);

################
# CS Tools -- download / update the cs-* daemon binaries from GitHub
# (c) napp-it.org 2026
#
# cs-aihelp / cs-sleeper are NOT bundled in napp-it cs. Their binaries are
# downloaded from the GitHub release and installed KEEPING the OS structure:
#   _my/tools/<tool>/<platform>.<arch>/<tool>[.exe]
# so that csweb-gui/data can be copied to another OS (on that OS the matching
# binary is resolved per platform; "download/update" fetches it if missing).
# The service/job settings menus just show "please download CS tools first".

sub my_action {

    my ($out, $var);
    eval { &mylib_menue_system };
    &load_lib('aihelplib.pl');      # ai_esc/ai_trim + cstoolslib (registry/download)

    my $member = $in{'member'};
    my $base   = "/cgi-bin/admin.pl?id=$in{'id'}&member=$in{'member'}&l1=$in{'l1'}&l2=$in{'l2'}&l3=$in{'l3'}";
    print "<script language='javascript'>\$('#hl').html('CS Tools Download -- $member')</script>\n";

    # --------------------------------------------------------- download action
    # cs_rc_26.10.01.1 (Gea: "download/update all tools ergaenzen"): download=all installs/updates every tool that
    # has a release asset for the selected member's OS (cs-imageindex is skipped: noall => 1, ~130 MB).
    if (($in{'download'} // '') eq 'all') {
        my ($ap, $aa) = cstools_member_platform();
        my ($n_ok, $n_err, $n_skip) = (0, 0, 0);
        my $res = '';
        for my $e (@{cstools_registry()}) {
            my ($t_platform) = $e->{frontend} ? cstools_platform() : ($ap);
            if ($e->{noall} || cstools_asset_platform($e, $t_platform) eq '') {
                $n_skip++;
                $res .= "<div style='color:#888'>skipped: " . ai_esc($e->{name}) . ($e->{noall} ? " (own download button)" : " (not available on $t_platform)") . "</div>\n";
                next;
            }
            my ($ok, $msg) = cstools_download($e->{key}, 1);
            if ($ok) { $n_ok++;  $res .= "<div style='color:#060'>ok: " . ai_esc($msg) . "</div>\n"; }
            else     { $n_err++; $res .= "<div style='color:#a00'>error: " . ai_esc($e->{name}) . " -- " . ai_esc($msg) . "</div>\n"; }
        }
        my $col = $n_err ? '#fee;border:1px solid #faa' : '#dfd;border:1px solid #6a6';
        print "<div style='background:$col;border-radius:4px;padding:6px 10px;display:inline-block'><b>download/update all: $n_ok ok, $n_err failed, $n_skip skipped</b><br>\n$res</div><br><br>\n";
        print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 6000);</script>\n";
        &log_end;
        return;
    }
    if (($in{'download'} // '') ne '') {
        my $tool = $in{'download'};
        $tool =~ s/[^a-z0-9_]//g;
        my ($ok, $msg) = cstools_download($tool, 1);
        # cs_26.08.29: print (COND ? A : B) . X  would print ONLY the
        # conditional (perl list-operator paren rule) and silently drop
        # $msg + "</div>" -- the "empty green button" Gea reported.
        # The whole concatenation must be inside the print parens.
        print (($ok
            ? "<div style='color:#060;background:#dfd;border:1px solid #6a6;border-radius:4px;padding:6px 10px;display:inline-block'>"
            : "<div style='color:#a00;background:#fee;border:1px solid #faa;border-radius:4px;padding:6px 10px;display:inline-block'>")
            . ai_esc($msg) . "</div><br><br>\n");
        if ($ok && $tool eq 'aihelp') {
            print "<span style='color:#888;font-size:11px'>cs-aihelp downloaded -- configure/start it under System &gt; Services &gt; AI Helpdesk.</span><br><br>\n";
        }
        print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 2500);</script>\n";
        &log_end;
        return;
    }

    # cs_rc_26.09.02_02 (Gea: "die model downloads in cs tools gehoeren da
    # nicht hin"): the ollama_pull/ollama_rm/llama_rm/catalog_rebuild/
    # llama_catalog_rebuild/llama_pull/ollama_action in{} handlers that used
    # to live here moved to System > Services > AI Local Setup, together
    # with the "AI Helpdesk models" section further down. Only the APP
    # BINARY download/update (table "Local AI app" below) stays here.

    my $dl_form = sub {
        my ($tool, $label) = @_;
        # cs_26.08.29 (Gea: "clicked download, only an empty green button instead
        # of 'downloading, please wait'"). The POST is synchronous and webserver.pl
        # buffers the whole CGI response, so the browser shows NO feedback while
        # the download runs. onsubmit: disable the button and show "please wait"
        # immediately -- that state stays visible for the whole blocking nav.
        return "<form method='post' action='/cgi-bin/admin.pl' style='display:inline'"
            . " onsubmit='var b=this.querySelector(\"input[type=submit]\");b.disabled=true;b.value=\"downloading, please wait...\";return true;'>"
            . "<input type='hidden' name='member' value=\"" . ai_esc($in{'member'}) . "\">"
            . "<input type='hidden' name='id' value=\"" . ai_esc($in{'id'}) . "\">"
            . "<input type='hidden' name='l1' value=\"" . ai_esc($in{'l1'}) . "\">"
            . "<input type='hidden' name='l2' value=\"" . ai_esc($in{'l2'}) . "\">"
            . "<input type='hidden' name='l3' value=\"" . ai_esc($in{'l3'}) . "\">"
            . "<input type='hidden' name='action' value=\"" . ai_esc($in{'action'}) . "\">"
            . "<input type='hidden' name='download' value=\"" . ai_esc($tool) . "\">"
            . "<input type='submit' value=\"" . ai_esc($label) . "\"></form>";
    };

    # ---- table 1: all CS tools (100% width) ----
    my $rows = "<tr style='background:#eee'><th style='text-align:left;padding:4px 8px'>CS tool</th>"
        . "<th style='text-align:left;padding:4px 8px'>Current</th>"
        . "<th style='text-align:left;padding:4px 8px'>Newest</th>"
        . "<th style='text-align:left;padding:4px 8px'>Action</th></tr>\n";
    my ($my_platform, $my_arch) = cstools_member_platform();   # member OS/arch (member tools)
    for my $e (@{cstools_registry()}) {
        # cs-aihelp runs on the frontend -> use the frontend OS/arch for its
        # asset availability; all other tools run on the selected member.
        my ($t_platform, $t_arch) = $e->{frontend}
            ? cstools_platform()
            : ($my_platform, $my_arch);
        my ($present, $ver) = cstools_installed($e->{key});
        my $cur = $present ? ai_esc($ver) : "<span style='color:#a00'>not installed</span>";
        my $new = ai_esc(cstools_latest_tag($e->{repo}));
        $new = '<i>? (GitHub)</i>' if $new eq '';
        # cs_26.08.25 (Gea: "csfreeze4snap geht nicht" -- e.g. cs-freeze4snap
        # only ships a Linux asset (Windows has no fsfreeze equivalent; VSS
        # would need a separate tool). Previously the button was shown
        # regardless and only failed with a generic error after clicking.
        # Now: grey out + explain up front for tools with no asset for this
        # OS, instead of letting the user hit an avoidable error.
        my $supported = (cstools_asset_platform($e, $t_platform) ne '');
        my $action_html = $supported
            ? $dl_form->($e->{key}, 'download/update')
            : "<span style='color:#888;font-size:11px'>not available on this OS ($t_platform/$t_arch)</span>";
        $rows .= "<tr><td style='padding:4px 8px'>" . ai_esc($e->{name})
            . "<br><span style='color:#888;font-size:11px'>" . ai_esc($e->{desc}) . "</span></td>"
            . "<td style='padding:4px 8px'>$cur</td>"
            . "<td style='padding:4px 8px'>$new</td>"
            . "<td style='padding:4px 8px'>$action_html</td></tr>\n";
    }
    print "<b>CS tools (GitHub download/update)</b> &nbsp; " . $dl_form->('all', 'download/update all tools')
        . " <span style='color:#888;font-size:11px'>(all tools available for this OS; cs-imageindex has its own button)</span><br><br>\n";
    print "<table width='100%' style='border-collapse:collapse;border:1px solid #ccc'>$rows</table><br>\n";

    # ---- D. local AI app download (Ollama): newest/installed/remark/action ----
    # (placed BEFORE "AI Helpdesk models" cs_26.08.31 -- Gea)
    my ($ollama_models, $ollama_ok) = ai_ollama_models();
    # local AI app detection follows the SELECTED MEMBER (same as the CS tools
    # above): $my_platform comes from cstools_member_platform() at line ~131.
    my $ollama_ver = ai_ollama_version();
    my $ollama_newest = cstools_latest_tag('ollama/ollama');
    $ollama_newest =~ s/^v//;
    my $is_windows = ($my_platform eq 'mswin');
    my $is_macos   = ($my_platform eq 'darwin');
    my $is_linux   = ($my_platform eq 'linux');
    my $is_illumos = ($my_platform eq 'illumos');
    my $is_solaris = ($my_platform eq 'solaris');
    my $is_freebsd = ($my_platform eq 'freebsd');
    my $unsupported_os = ($my_platform =~ /^(openbsd|netbsd|dragonfly)$/) ? 1 : 0;
    # cs_rc_26.09.01_02 (Gea: "modellauswahl je nach installierter app, bei
    # beiden selector"): hoisted out of the illumos-only block below so the
    # "AI Helpdesk models" section further down can gate its Ollama/Llama-cpp
    # catalog blocks on ACTUAL install state, not just OS family.
    my $llama_ver = '';
    my $llama_up  = 0;
    my $installed = $ollama_ver ne '' ? ai_esc($ollama_ver)
        : $unsupported_os ? '<span style="color:#888">-</span>'
        : '<span style="color:#a00">not installed</span>';
    my $remark = $unsupported_os
        ? "<span style='color:#a00'><b>unsupported OS</b></span>"
        : ($ollama_ok
            ? "<span style='color:darkgreen'><b>running</b></span>"
            : "<span style='color:#a00'><b>not running</b></span>");
    my $action_html;
    if ($unsupported_os) {
        $action_html = "<span style='color:#888'>n/a</span>";
    } elsif ($is_solaris) {
        # Oracle Solaris: no official Ollama build
        $action_html = "<span style='color:#888'>download n.a.</span>";
    } elsif ($is_illumos) {
        # Illumos: no Ollama package -- use llama.cpp (separate row below)
        $action_html = "<span style='color:#888'>n.a. on Illumos</span>";
    } elsif ($is_freebsd) {
        $action_html = "<code>pkg install ollama</code>";
    } else {
        # windows / macos / linux: only a link to the official Ollama download
        # page -- no direct per-OS download and no start/stop button here
        # (start/stop lives in System > Services > AI Helpdesk).
        my $dl = 'https://ollama.com/download';
        my $dl_label = ($ollama_ver ne '' && $ollama_newest ne '' && $ollama_ver ne $ollama_newest)
            ? 'update' : 'download';
        $action_html = "<a href='$dl' target='_blank'><b>$dl_label</b></a>";
    }
    # cs_rc_26.08.31.24/26: extra Leerzeile VOR der Ueberschrift (Abstand zur
    # CS-tools-Tabelle davor) + Ueberschrift "Download local AI app" ->
    # "Local AI app" (Gea).
    print "<br>\n";
    print "<b>Local AI app</b><br>\n";
    my $drows = "Ollama (local LLM)\t" . ai_esc($ollama_newest) . "\t$installed\t$remark\t$action_html";
    if ($is_illumos) {
        # alternative local LLM for illumos -- separate row (Gea 31.08.26)
        # newest = GitHub releases/latest (same value as
        # `gh release view --repo ggml-org/llama.cpp` / curl releases/latest);
        # bXXXX nightly builds are prereleases and are skipped.
        my $llama_newest = cstools_latest_tag('ggml-org/llama.cpp');
        $llama_newest =~ s/^v//;
        # cs_rc_26.08.31.27 (Gea): "Installed" + "Remark" fuer llama.cpp auf dem
        # SELECTED MEMBER. Install: cs-scripts/illumos build_llamacpp_omnios.sh
        # baut nach /root/llama-server (verifiziert 192.168.2.189, OmniOS
        # r151058). Version: "--version" erste Zeile, "version:"-Prefix und
        # "(build/commit)"-Klammer entfernt -> z.B. "0.3.0-dev". Remark:
        # "running"/"not running" via pgrep -x llama-server.
        my $llama_bin  = '/root/llama-server';
        if (cstools_member_has($llama_bin)) {
            # Gotcha #22/23 (behaviours.info): &exe's fast-path has no shell,
            # so "| head -1" is not a pipe here -- it would just be passed as
            # a literal argument. llama-server prints "version: ..." on line 1
            # and a separate "built with ..." line 2; take line 1 in Perl
            # instead, or the 2nd line leaks into $llama_ver (raw \n) and
            # breaks the tab/newline-delimited table into a bogus extra row.
            my $vraw = &exe("'$llama_bin' --version 2>&1") // '';
            my $v = (split /\n/, $vraw)[0] // '';
            $v =~ s/^\s+|\s+$//g;
            $v =~ s/^version:\s*//i;
            $v =~ s/\s*\(.*//;            # "(build 1, commit ...)" entfernen
            $llama_ver = ($v ne '' && $v !~ /error|usage/i) ? $v : '?';
            my $pid = &exe("pgrep -x llama-server 2>/dev/null") // '';
            $pid =~ s/^\s+|\s+$//g;
            $llama_up = ($pid =~ /^\d+(\s+\d+)*$/) ? 1 : 0;
        }
        my $llama_installed = $llama_ver ne ''
            ? ai_esc($llama_ver)
            : "<span style='color:#a00'>not installed</span>";
        my $llama_remark = $llama_ver eq ''
            ? "<span style='color:#a00'><b>not running</b></span>"
            : ($llama_up
                ? "<span style='color:darkgreen'><b>running</b></span>"
                : "<span style='color:#a00'><b>not running</b></span>");
        # cs_rc_26.09.01.07: show a short "[OmniOS Installer]" link to the
        # build-script folder instead of the raw URL (Gea) -- same target,
        # cleaner display.
        $drows .= "\nLlama-cpp\t" . ai_esc($llama_newest || '-') . "\t$llama_installed\t$llama_remark\t"
            . "<a href='https://llama-cpp.com/' target='_blank'><b>download</b></a>"
            . " <a href='https://github.com/guenther-alka/cs-scripts/tree/main/illumos' target='_blank'>[OmniOS Installer]</a>";
    }
    # cs_rc_26.08.31.23: "Download local AI app" DIREKT vor der Tabelle --
    # das in .21 eingefuegte extra <br><br> vor der Tabelle entfernt (Gea).
    print &list2table("Tool\tNewest\tInstalled\tState\tRemark\n$drows", "100%,150px,130px,150px,340px", "sort2", "", "n");
    print "<br><br>\n";   # extra blank line after the table
    print "<b>AI Helpdesk models</b><br>\n";

    # cs_rc_26.09.02_02 (Gea: "die model downloads in cs tools gehoeren da
    # nicht hin"): the whole "AI Helpdesk models" section (installed-models
    # tables, catalog filter/pull selectors, manual pull, remove, catalog
    # rebuild -- for both Ollama and Llama-cpp) moved to System > Services >
    # AI Local Setup. This table stays -- APP BINARY download/update only.
    print "<span style='color:#888'>Local AI (Ollama / Llama-cpp) service status, "
        . "start/stop, options and model selection: see <b>System &gt; Services &gt; "
        . "AI Local Setup</b>.</span><br><br>\n";

    if (0) {
    # ---- dead code below, kept temporarily for the removal edit anchor,
    # deleted in the same pass (see next edit_block) ----
    # shared catalog filter+pull renderer (Ollama and Llama-cpp catalogs
    # have the same record shape: tag/size_gb/param_b/vision/age_days/
    # quant -- $prefix keeps the JS globals/element ids from colliding if
    # both blocks are on the page at once).
    my $catalog_block = sub {
        my ($prefix, $recs, $pull_action, $pull_field) = @_;
        my @proj;
        for my $r (@$recs) {
            # cs_rc_26.09.01_05 (Gea: "beim hinzufuegen aber nur die
            # gueltigen modelle anzeigen"): skip catalog records that
            # aren't actually pullable -- a bare tag with no real size is
            # typically a family-level placeholder that leaked into the
            # per-tag view (--list-shaped data, size_gb/context/etc all 0),
            # and for Llama-cpp specifically (records that carry a "url"
            # key at all) a missing url/file would make "pull" silently
            # fail exactly like ai_llama_pull_bg()'s own "catalog entry has
            # no download url" check -- better to not list it as addable
            # in the first place than to offer a pull link that can't work.
            next if ($r->{tag} // '') eq '';
            next unless ($r->{size_gb} || 0) > 0;
            if (exists $r->{url}) {
                next if ($r->{url} // '') eq '' || ($r->{file} // '') eq '';
            }
            push @proj, {
                tag     => $r->{tag},
                size_gb => $r->{size_gb} || 0,
                param_b => $r->{param_b} || 0,
                vision  => (ref($r->{input}) eq 'ARRAY' && grep { $_ eq 'image' } @{$r->{input}}) ? 1 : 0,
                age_days => $r->{age_days} || 0,
                quant   => $r->{quant} || '',
            };
        }
        my $base_js = "/cgi-bin/admin.pl?id=$in{'id'}&member=$member&l1=$in{'l1'}&l2=$in{'l2'}&l3=$in{'l3'}";
        print "<script>var ${prefix}_CATALOG = " . encode_json(\@proj) . ";\n"
            . "var ${prefix}_BASE = " . encode_json($base_js) . ";</script>\n";
        print " &nbsp;&nbsp;<b>Filter catalog:</b> "
            . "Hardware-need <select id='f_hw_$prefix' onchange='renderCat_$prefix()'><option value=''>all</option>"
            . "<option value='low'>low</option><option value='medium'>medium</option><option value='high'>high</option></select> "
            . "Size <select id='f_sz_$prefix' onchange='renderCat_$prefix()'><option value=''>all</option>"
            . "<option value='small'>small</option><option value='medium'>medium</option><option value='large'>large</option></select> "
            . "<label><input type='checkbox' id='f_nw_$prefix' onchange='renderCat_$prefix()'> only newer 12 months</label> "
            . "<label><input type='checkbox' id='f_vi_$prefix' onchange='renderCat_$prefix()'> vision capable</label> "
            . "Name contains <input type='text' id='f_q_$prefix' placeholder='ex deep' oninput='renderCat_$prefix()' style='width:110px'><br><br>\n";
        print "<div id='cat_count_$prefix'></div>\n";
        print "<div id='cat_table_$prefix'></div>\n";
        print "<script>\n"
            . "function _esc_$prefix(s){return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');}\n"
            . "function _hw_$prefix(p){ if(!p||p<=0)return ''; if(p<=7)return 'low'; if(p<=14)return 'medium'; return 'high'; }\n"
            . "function renderCat_$prefix(){\n"
            . "  var hw=document.getElementById('f_hw_$prefix').value, sz=document.getElementById('f_sz_$prefix').value;\n"
            . "  var nw=document.getElementById('f_nw_$prefix').checked, vi=document.getElementById('f_vi_$prefix').checked;\n"
            . "  var q=document.getElementById('f_q_$prefix').value.toLowerCase().trim();\n"
            . "  var out=[];\n"
            . "  for(var i=0;i<${prefix}_CATALOG.length;i++){\n"
            . "    var r=${prefix}_CATALOG[i];\n"
            . "    if(hw && !( (hw=='low'&&r.param_b>0&&r.param_b<=7)||(hw=='medium'&&r.param_b>7&&r.param_b<=14)||(hw=='high'&&r.param_b>14) )) continue;\n"
            . "    if(sz && !( (sz=='small'&&r.size_gb>0&&r.size_gb<5)||(sz=='medium'&&r.size_gb>=5&&r.size_gb<=15)||(sz=='large'&&r.size_gb>15) )) continue;\n"
            . "    if(nw && !(r.age_days<=365)) continue;\n"
            . "    if(vi && !r.vision) continue;\n"
            . "    if(q && r.tag.toLowerCase().indexOf(q)<0) continue;\n"
            . "    out.push(r);\n"
            . "  }\n"
            . "  out.sort(function(a,b){return a.tag<b.tag?-1:1;});\n"
            . "  document.getElementById('cat_count_$prefix').innerHTML='<b>'+out.length+'</b> models';\n"
            . "  if(!out.length){document.getElementById('cat_table_$prefix').innerHTML='<i>no matching models</i>';return;}\n"
            . "  var h='<br><table border=\"1\" cellpadding=\"4\" cellspacing=\"0\" style=\"border-collapse:collapse\"><tr><th style=\"padding:4px 12px\">Model tag</th><th style=\"padding:4px 12px\">Hardware need</th><th style=\"padding:4px 12px\">Newer 12m</th><th style=\"padding:4px 12px\">Size</th><th style=\"padding:4px 12px\">Vision</th><th style=\"padding:4px 12px\">Params</th><th style=\"padding:4px 12px\">Quant</th><th style=\"padding:4px 12px\">Action</th></tr>';\n"
            . "  for(var j=0;j<out.length;j++){\n"
            . "    var r=out[j];\n"
            . "    h+='<tr><td style=\"padding:4px 12px\">'+_esc_$prefix(r.tag)+'</td><td style=\"padding:4px 12px\">'+_hw_$prefix(r.param_b)+'</td><td style=\"padding:4px 12px\">'+(r.age_days<=365?'yes':'no')+'</td><td style=\"padding:4px 12px\">'+(r.size_gb?r.size_gb.toFixed(1)+' GB':'')+'</td><td style=\"padding:4px 12px\">'+(r.vision?'yes':'')+'</td><td style=\"padding:4px 12px\">'+(r.param_b||'')+'</td><td style=\"padding:4px 12px\">'+_esc_$prefix(r.quant)+'</td>'\n"
            . "      +'<td style=\"padding:4px 12px\"><a href=\"'+${prefix}_BASE+'&amp;$pull_action=1&amp;$pull_field='+encodeURIComponent(r.tag)+'\">pull</a></td></tr>';\n"
            . "  }\n"
            . "  h+='</table>';\n"
            . "  document.getElementById('cat_table_$prefix').innerHTML=h;\n"
            . "}\n"
            . "renderCat_$prefix();\n"
            . "</script>\n";
    };

    my $hidden_fields = "<input type='hidden' name='member' value=\"" . ai_esc($in{'member'}) . "\">"
        . "<input type='hidden' name='id' value=\"" . ai_esc($in{'id'}) . "\">"
        . "<input type='hidden' name='l1' value=\"" . ai_esc($in{'l1'}) . "\">"
        . "<input type='hidden' name='l2' value=\"" . ai_esc($in{'l2'}) . "\">"
        . "<input type='hidden' name='l3' value=\"" . ai_esc($in{'l3'}) . "\">"
        . "<input type='hidden' name='action' value=\"" . ai_esc($in{'action'}) . "\">";

    # ============================================================ Ollama
    if ($ollama_ver ne '') {
        print "<u>Ollama</u><br>\n";

        my ($mrows, $mok) = ai_ollama_models_detail();
        if (!$mok) {
            print "Currently installed locally (Ollama): <span style='color:#a00'>Ollama not reachable</span><br>\n";
        } elsif (!@$mrows) {
            print "Currently installed locally (Ollama): <i>no models pulled yet</i><br>\n";
        } else {
            print "Currently installed locally (Ollama):<br>\n";
            my $mlist = "Name\tHardware need\tNewer 12m\tSize\tVision\tParameters\tQuantization\tAction\n";
            for my $r (@$mrows) {
                my $nm = ai_esc($r->{name});
                my $hw = hw_need($r->{param});
                my $rm = "$base&amp;ollama_rm=" . URI::Escape::uri_escape($r->{name});
                $mlist .= "$nm\t$hw\t" . ($r->{newer} ? 'yes' : 'no') . "\t"
                        . ai_esc($r->{size_human}) . "\t"
                        . ($r->{vision} ? 'yes' : '') . "\t"
                        . ai_esc($r->{param}) . "\t" . ai_esc($r->{quant}) . "\t"
                        . "<a href='$rm' style='color:#c00' onclick=\"return(confirm('Remove $nm?'))\">remove</a>\n";
            }
            print &list2table($mlist, "100%,110px,90px,90px,70px,90px,110px,90px", "sort2", "", "n");
        }
        print "<br>\n";

        my ($cat_recs, $cat_built, $cat_err) = ai_ollama_catalog({});
        my $cat_date = $cat_built ? scalar(localtime($cat_built)) : '<i>not built yet</i>';
        print "Ollama catalog: <b>$cat_date</b> ";
        # cs_rc_26.09.01_05 (Gea: "den rebuild link nur noch rebuild model
        # catalog benennen (macht ollama und cpp)"): one combined button --
        # submits BOTH catalog_rebuild and llama_catalog_rebuild in the same
        # POST, so either app's rebuild button refreshes both catalogs.
        # Harmless to trigger the other app's rebuild even when that app
        # isn't installed on this member -- both rebuilds run entirely on
        # the frontend (no member/network dependency on the "wrong" app).
        print "<form method='post' action='/cgi-bin/admin.pl' style='display:inline'>$hidden_fields"
            . "<input type='hidden' name='catalog_rebuild' value='1'>"
            . "<input type='hidden' name='llama_catalog_rebuild' value='1'>"
            . "<input type='submit' value='rebuild model catalog' style='padding:2px 8px'></form>";
        my ($rb_state, $rb_age, $rb_msg) = ai_ollama_catalog_rebuild_status();
        if ($rb_state eq 'running') {
            print "<br><span style='color:#c60'>rebuilding in background ($rb_msg) -- this can take several minutes</span><br>\n";
            print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 15000);</script>\n";
        }
        if ($cat_err ne '') {
            print "<br><span style='color:#a00'>" . ai_esc($cat_err) . "</span><br>\n";
        } else {
            $catalog_block->('OLLAMA', $cat_recs, 'ollama_pull', 'ollama_model');
            print "<br><br><hr>\n";
        }

        # manual pull fallback (the catalog above covers official models; custom tags here)
        print "<form method='post' action='/cgi-bin/admin.pl' style='display:inline'>$hidden_fields"
            . "<input type='hidden' name='ollama_pull' value='1'>"
            . "<input type='text' name='ollama_model' value='' placeholder='pull a tag manually, ex qwen2.5:7b' style='width:200px'>"
            . " <input type='submit' value='Pull model' style='padding:2px 8px'></form><br>\n";

        # live pull status (cs_26.08.25): what ai_ollama_pull_bg() is doing
        # for the most recently requested model (?pull_model=... after the
        # redirect above); auto-refreshes the page while still running.
        my $watch_model = ai_trim($in{'pull_model'} // '');
        $watch_model =~ s/[^A-Za-z0-9:._-]//g;
        if ($watch_model ne '') {
            my @st = ai_ollama_pull_status($watch_model);
            if (@st) {
                my ($state, $age, $smsg) = @st;
                my %box = (
                    starting => ['#fffbe0', '#e0c060', 'starting'],
                    pulling  => ['#fffbe0', '#e0c060', 'pulling'],
                    done     => ['#dfd',    '#6a6',    'done'],
                    error    => ['#fee',    '#faa',    'error'],
                );
                my $b = $box{$state} || ['#eee', '#ccc', $state];
                print "<br><div style='background:$b->[0];border:1px solid $b->[1];border-radius:4px;padding:6px 10px;display:inline-block'>"
                    . "<b>pull '" . ai_esc($watch_model) . "': $b->[2]</b>"
                    . " (" . $age . "s ago) -- " . ai_esc($smsg) . "</div><br>\n";
                if ($state eq 'starting' || $state eq 'pulling') {
                    my $refresh = "$base&pull_model=" . ai_esc($watch_model);
                    print "<script>setTimeout(function(){ window.location.href=\"$refresh\"; }, 4000);</script>\n";
                }
            }
        }
        print "<br>\n";
    } else {
        print "<i>Ollama not installed on this member -- see 'Local AI app' above.</i><br><br>\n";
    }

    # ========================================================== Llama-cpp
    if ($llama_ver ne '') {
        print "<u>Llama-cpp</u><br>\n";
        # cs_rc_26.09.02 (Gea: dead code, disclaimer no longer applies --
        # llama-library.pl now sources hardware/vision/size directly from
        # HuggingFace, not from a curated table matched against Ollama.
        # This whole section is unreachable (if(0) below); kept only as a
        # cleanup-TODO anchor, see changelog.txt.)

        # cs_rc_26.09.01_04 (Gea: "llama liste installierter modelle ... an
        # ollama angleichen (hardware, vision, newer 12m etc)"): same
        # richer row shape as ai_ollama_models_detail() below, enriched via
        # catalog cross-reference (see that sub's own comment for why
        # "Newer 12m" renders "-" here instead of yes/no).
        my ($lrows, $lok) = ai_llama_models_detail();
        if (!$lok) {
            print "Currently installed locally (Llama cpp): <span style='color:#a00'>member not reachable</span><br>\n";
        } elsif (!@$lrows) {
            print "Currently installed locally (Llama cpp): <i>no models in /root/models yet</i><br>\n";
        } else {
            print "Currently installed locally (Llama cpp):<br>\n";
            my $llist = "Name\tHardware need\tNewer 12m\tSize\tVision\tParameters\tQuantization\tAction\n";
            for my $r (@$lrows) {
                my $nm = ai_esc($r->{name});
                my $hw = hw_need($r->{param});
                my $rm = "$base&amp;llama_rm=" . URI::Escape::uri_escape($r->{name});
                $llist .= "$nm\t$hw\t" . (defined $r->{newer} ? ($r->{newer} ? 'yes' : 'no') : '-') . "\t"
                        . ai_esc($r->{size_human}) . "\t"
                        . ($r->{vision} ? 'yes' : '') . "\t"
                        . ai_esc($r->{param}) . "\t" . ai_esc($r->{quant}) . "\t"
                        . "<a href='$rm' style='color:#c00' onclick=\"return(confirm('Remove $nm?'))\">remove</a>\n";
            }
            print &list2table($llist, "100%,110px,90px,90px,70px,90px,110px,90px", "sort2", "", "n");
        }
        print "<br>\n";

        my ($lcat_recs, $lcat_built, $lcat_err) = ai_llama_catalog({});
        my $lcat_date = $lcat_built ? scalar(localtime($lcat_built)) : '<i>not built yet</i>';
        print "Llama-cpp catalog: <b>$lcat_date</b> ";
        # cs_rc_26.09.01_05: same combined button as the Ollama section
        # above -- see that comment.
        print "<form method='post' action='/cgi-bin/admin.pl' style='display:inline'>$hidden_fields"
            . "<input type='hidden' name='llama_catalog_rebuild' value='1'>"
            . "<input type='hidden' name='catalog_rebuild' value='1'>"
            . "<input type='submit' value='rebuild model catalog' style='padding:2px 8px'></form>";
        my ($lrb_state, $lrb_age, $lrb_msg) = ai_llama_catalog_rebuild_status();
        if ($lrb_state eq 'running') {
            print "<br><span style='color:#c60'>rebuilding in background ($lrb_msg)</span><br>\n";
            print "<script>setTimeout(function(){ window.location.href=\"$base\"; }, 5000);</script>\n";
        }
        if ($lcat_err ne '') {
            print "<br><span style='color:#a00'>" . ai_esc($lcat_err) . "</span><br>\n";
        } else {
            $catalog_block->('LLAMA', $lcat_recs, 'llama_pull', 'llama_tag');
            print "<br><br><hr>\n";
        }

        # live pull status: ai_llama_pull_bg() has no local child process --
        # ai_llama_pull_status() polls the member's filesystem live each
        # time this renders, keyed by ?pull_llama=<tag> from the redirect.
        my $watch_llama = ai_trim($in{'pull_llama'} // '');
        if ($watch_llama ne '') {
            my ($state, $smsg) = ai_llama_pull_status($watch_llama);
            my %box = (
                pulling => ['#fffbe0', '#e0c060', 'pulling'],
                done    => ['#dfd',    '#6a6',    'done'],
                error   => ['#fee',    '#faa',    'error'],
                unknown => ['#eee',    '#ccc',    'unknown'],
            );
            my $b = $box{$state} || ['#eee', '#ccc', $state];
            print "<br><div style='background:$b->[0];border:1px solid $b->[1];border-radius:4px;padding:6px 10px;display:inline-block'>"
                . "<b>pull '" . ai_esc($watch_llama) . "': $b->[2]</b> -- " . ai_esc($smsg) . "</div><br>\n";
            if ($state eq 'pulling') {
                my $refresh = "$base&pull_llama=" . URI::Escape::uri_escape($watch_llama);
                print "<script>setTimeout(function(){ window.location.href=\"$refresh\"; }, 5000);</script>\n";
            }
        }
        print "<br>\n";
    } elsif ($is_illumos) {
        print "<i>Llama-cpp not installed on this member -- see 'Local AI app' above "
            . "(<a href='https://github.com/guenther-alka/cs-scripts/tree/main/illumos' target='_blank'>OmniOS Installer</a>).</i><br><br>\n";
    }
    } #/ if(0) -- dead code end, see cs_rc_26.09.02_02 comment above

    print "<span style='color:#888;font-size:11px'>"
        . "Only the binary for the frontend OS is downloaded. The OS structure "
        . "(_my/tools/&lt;tool&gt;/&lt;platform&gt;.&lt;arch&gt;/) is kept, so csweb-gui/data can be copied to another OS "
        . "-- there the matching binary is resolved and can be fetched here if missing. "
        . "Newest versions are cached for 1 h (_cfg/cstools_versions).</span><br>\n";

    &log_end;
} #/ my_action

# classify a parameter string (e.g. "8.0B", "10.7B", "34B") into a
# hardware-need label low/medium/high (heuristic, see howto.ai/cs-scripts.info)
sub hw_need {
    my ($param) = @_;
    my ($n) = ($param // '') =~ /([0-9.]+)/;
    return 'unknown' unless defined $n;
    return 'low'    if $n <= 7;
    return 'medium' if $n <= 14;
    return 'high';
}

1;
