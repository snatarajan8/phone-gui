package io.github.snatarajan8.phonegui;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.util.regex.Pattern;

/**
 * PhoneGUI — one-tap lab session launcher (ADR-0001, ADR-0005, ADR-0006).
 *
 * <p>Each button fires Termux's documented RunCommand intent; Termux renders the
 * terminal and runs an ssh command that attaches to a tmux session on the lab
 * machine. This activity holds no session state of its own — tmux on the lab is
 * the single source of truth. Framework-only: no AndroidX, UI built in code.</p>
 */
public class MainActivity extends Activity {

    // Termux RunCommand contract — verified against termux-app source (master, 2026-12):
    // service com.termux.app.RunCommandService is exported and guarded by the
    // dangerous permission com.termux.permission.RUN_COMMAND; extras below are the
    // RUN_COMMAND_SERVICE.* constants from TermuxConstants.
    private static final String TERMUX_PACKAGE = "com.termux";
    private static final String TERMUX_SERVICE = "com.termux.app.RunCommandService";
    private static final String ACTION_RUN_COMMAND = "com.termux.RUN_COMMAND";
    private static final String EXTRA_COMMAND_PATH = "com.termux.RUN_COMMAND_PATH";
    private static final String EXTRA_COMMAND_ARGUMENTS = "com.termux.RUN_COMMAND_ARGUMENTS";
    private static final String EXTRA_COMMAND_BACKGROUND = "com.termux.RUN_COMMAND_BACKGROUND";
    private static final String PERMISSION_RUN_COMMAND = "com.termux.permission.RUN_COMMAND";
    private static final String TERMUX_BASH = "/data/data/com.termux/files/usr/bin/bash";

    private static final String PREFS = "phonegui";
    private static final String KEY_HOST = "host";
    private static final String KEY_USER = "user";
    private static final String DEFAULT_HOST = "amd-halo";   // Tailscale MagicDNS name
    private static final String DEFAULT_USER = "manicmessiah";

    private static final int REQ_PERMISSION = 100;

    // Settings input validation (docs/SECURITY.md F1): host/user are embedded into
    // a `bash -c` command string that Termux executes, so restrict them to
    // shell-safe characters. Host allows ':' for IPv6 tailnet addresses.
    private static final Pattern SAFE_HOST = Pattern.compile("[A-Za-z0-9._:-]+");
    private static final Pattern SAFE_USER = Pattern.compile("[A-Za-z0-9._-]+");

    private SharedPreferences prefs;
    private TextView footerView;
    private String pendingSession;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
        setContentView(buildUi(), new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT));
    }

    // ---------------------------------------------------------------- UI

    private View buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(24);
        root.setPadding(pad, dp(40), pad, pad);

        TextView title = new TextView(this);
        title.setText(R.string.app_name);
        title.setTextSize(28f);
        title.setGravity(Gravity.CENTER);
        root.addView(title, matchWrap());

        TextView subtitle = new TextView(this);
        subtitle.setText(R.string.subtitle);
        subtitle.setTextSize(14f);
        subtitle.setGravity(Gravity.CENTER);
        subtitle.setPadding(0, dp(8), 0, dp(32));
        root.addView(subtitle, matchWrap());

        root.addView(sessionButton(R.string.btn_claude, "claude"));
        root.addView(sessionButton(R.string.btn_opencode, "opencode"));
        root.addView(sessionButton(R.string.btn_shell, "shell"));

        Button settings = new Button(this);
        settings.setText(R.string.btn_settings);
        settings.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { showSettingsDialog(); }
        });
        LinearLayout.LayoutParams sp = matchWrap();
        sp.topMargin = dp(24);
        sp.height = dp(56);
        root.addView(settings, sp);

        footerView = new TextView(this);
        footerView.setTextSize(13f);
        footerView.setGravity(Gravity.CENTER);
        footerView.setPadding(0, dp(24), 0, 0);
        root.addView(footerView, matchWrap());
        updateFooter();

        return root;
    }

    private Button sessionButton(int labelRes, final String session) {
        Button b = new Button(this);
        b.setText(labelRes);
        b.setTextSize(18f);
        b.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { onSessionClicked(session); }
        });
        LinearLayout.LayoutParams lp = matchWrap();
        lp.topMargin = dp(12);
        lp.height = dp(72);
        b.setLayoutParams(lp);
        return b;
    }

    private LinearLayout.LayoutParams matchWrap() {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        return lp;
    }

    private int dp(int v) {
        return (int) TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }

    private void updateFooter() {
        footerView.setText(getString(R.string.footer_target, user(), host()));
    }

    // ------------------------------------------------------------- actions

    private void onSessionClicked(String session) {
        if (!termuxInstalled()) {
            showTermuxMissingDialog();
            return;
        }
        if (checkSelfPermission(PERMISSION_RUN_COMMAND) != PackageManager.PERMISSION_GRANTED) {
            pendingSession = session;
            requestPermissions(new String[] {PERMISSION_RUN_COMMAND}, REQ_PERMISSION);
            return;
        }
        launchSession(session);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != REQ_PERMISSION) return;
        String session = pendingSession;
        pendingSession = null;
        if (session == null) return;
        if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            launchSession(session);
        } else {
            Toast.makeText(this, R.string.permission_denied, Toast.LENGTH_LONG).show();
        }
    }

    private void launchSession(String session) {
        Intent intent = new Intent(ACTION_RUN_COMMAND);
        intent.setClassName(TERMUX_PACKAGE, TERMUX_SERVICE);
        intent.putExtra(EXTRA_COMMAND_PATH, TERMUX_BASH);
        intent.putExtra(EXTRA_COMMAND_ARGUMENTS, new String[] {"-c", sshCommand(session)});
        intent.putExtra(EXTRA_COMMAND_BACKGROUND, false); // Termux terminal session (foreground)
        try {
            startService(intent);
            Toast.makeText(this, getString(R.string.toast_launched, session, host()),
                    Toast.LENGTH_SHORT).show();
        } catch (ActivityNotFoundException e) {
            showTermuxMissingDialog();
        } catch (SecurityException e) {
            Toast.makeText(this, R.string.permission_denied, Toast.LENGTH_LONG).show();
        }
    }

    /**
     * The command Termux runs. -tt forces a tty (tmux needs one); host key checking
     * is accept-new (TOFU on first connect, ADR-0003); the remote command is the
     * tmux create-or-attach launcher installed by server/setup.sh.
     */
    private String sshCommand(String session) {
        return "ssh -tt -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 "
                + user() + "@" + host() + " '~/bin/lab-" + session + "'";
    }

    private void showSettingsDialog() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(24);
        layout.setPadding(pad, pad, pad, 0);

        final EditText hostField = labelledField(R.string.settings_host,
                prefs.getString(KEY_HOST, DEFAULT_HOST));
        final EditText userField = labelledField(R.string.settings_user,
                prefs.getString(KEY_USER, DEFAULT_USER));
        layout.addView(hostField);
        layout.addView(userField);

        new AlertDialog.Builder(this)
                .setTitle(R.string.btn_settings)
                .setView(layout)
                .setPositiveButton(android.R.string.ok, new DialogInterface.OnClickListener() {
                    @Override public void onClick(DialogInterface d, int w) {
                        String h = hostField.getText().toString().trim();
                        String u = userField.getText().toString().trim();
                        if (!SAFE_HOST.matcher(h).matches() || !SAFE_USER.matcher(u).matches()) {
                            Toast.makeText(MainActivity.this, R.string.settings_invalid,
                                    Toast.LENGTH_LONG).show();
                            return;
                        }
                        prefs.edit().putString(KEY_HOST, h).putString(KEY_USER, u).apply();
                        updateFooter();
                    }
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private EditText labelledField(int labelRes, String value) {
        EditText et = new EditText(this);
        et.setHint(labelRes);
        et.setText(value);
        et.setInputType(android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        et.setLayoutParams(lp);
        return et;
    }

    private void showTermuxMissingDialog() {
        new AlertDialog.Builder(this)
                .setTitle(R.string.termux_missing_title)
                .setMessage(R.string.termux_missing_body)
                .setPositiveButton(R.string.open_fdroid, new DialogInterface.OnClickListener() {
                    @Override public void onClick(DialogInterface d, int w) {
                        openUrl("https://f-droid.org/packages/com.termux/");
                    }
                })
                .setNegativeButton(R.string.open_github, new DialogInterface.OnClickListener() {
                    @Override public void onClick(DialogInterface d, int w) {
                        openUrl("https://github.com/termux/termux-app/releases");
                    }
                })
                .show();
    }

    private void openUrl(String url) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, url, Toast.LENGTH_LONG).show();
        }
    }

    private boolean termuxInstalled() {
        try {
            getPackageManager().getPackageInfo(TERMUX_PACKAGE, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }

    private String host() {
        String h = prefs.getString(KEY_HOST, DEFAULT_HOST);
        return h == null || h.isEmpty() ? DEFAULT_HOST : h;
    }

    private String user() {
        String u = prefs.getString(KEY_USER, DEFAULT_USER);
        return u == null || u.isEmpty() ? DEFAULT_USER : u;
    }
}