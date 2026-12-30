package com.mi9t.hackios.menu;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Environment;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.io.InputStreamReader;
import java.util.concurrent.TimeUnit;

/**
 * Mi9T iOS — меню запуска iOS 27 с телефона (davinci).
 *
 * Честно о границах: финальную загрузку iOS выполняет компьютер командой
 * fastboot boot (телефон сам себе fastboot boot дать не может). Это меню
 * показывает состояние iOS-установки на устройстве, проверяет файлы запуска
 * и одной кнопкой (root) перезагружает телефон в fastboot.
 */
public class MainActivity extends Activity {

    private static final int BG = Color.parseColor("#050505");
    private static final int PANEL = Color.parseColor("#111111");
    private static final int STROKE = Color.parseColor("#2A2A2E");
    private static final int TXT = Color.parseColor("#F5F5F5");
    private static final int MUT = Color.parseColor("#9A9A9A");
    private static final int MUT2 = Color.parseColor("#5E5E5E");
    private static final int WHITE = Color.parseColor("#FFFFFF");
    private static final int BLACK = Color.parseColor("#000000");

    private TextView dotPartition;
    private TextView textPartition;
    private TextView dotFiles;
    private TextView textFiles;
    private TextView dotRoot;
    private TextView textRoot;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().setBackgroundDrawableResource(android.R.color.black);
        setContentView(buildUi());
        refreshStatus();
    }

    // ---------- UI ----------

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private GradientDrawable rounded(int fill, int stroke, float radiusDp) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(fill);
        if (stroke != 0) {
            d.setStroke(dp(1), stroke);
        }
        d.setCornerRadius(dp(radiusDp));
        return d;
    }

    private TextView label(String text, float size, int color, boolean bold) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(size);
        t.setTextColor(color);
        t.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
        return t;
    }

    private TextView monoLabel(String text, float size, int color) {
        TextView t = label(text, size, color, false);
        t.setTypeface(Typeface.MONOSPACE);
        return t;
    }

    private LinearLayout.LayoutParams margins(int top, int bottom) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(top);
        lp.bottomMargin = dp(bottom);
        return lp;
    }

    private Button bigButton(String text, boolean primary, View.OnClickListener listener) {
        Button b = new Button(this);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(16);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(16), dp(16), dp(16), dp(16));
        if (primary) {
            b.setTextColor(BLACK);
            b.setBackground(rounded(WHITE, 0, 16));
        } else {
            b.setTextColor(TXT);
            b.setBackground(rounded(Color.TRANSPARENT, STROKE, 16));
        }
        b.setOnClickListener(listener);
        return b;
    }

    private static class StatusRow {
        TextView dot;
        TextView text;
    }

    private StatusRow statusRow(LinearLayout parent) {
        StatusRow row = new StatusRow();
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(10);
        line.setLayoutParams(lp);

        row.dot = label("\u25CF", 11, MUT2, false);
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        dotLp.rightMargin = dp(10);
        row.dot.setLayoutParams(dotLp);

        row.text = label("", 15, TXT, false);
        row.text.setLayoutParams(new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));

        line.addView(row.dot);
        line.addView(row.text);
        parent.addView(line);
        return row;
    }

    private View buildUi() {
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(BG);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(22), dp(30), dp(22), dp(28));
        scroll.addView(root);

        TextView eyebrow = monoLabel("MI9T-HACKIOS \u00B7 ANDROID MENU", 11, MUT2);
        eyebrow.setLetterSpacing(0.18f);
        root.addView(eyebrow);

        TextView title = label("iOS 27", 42, WHITE, true);
        LinearLayout.LayoutParams titleLp = margins(10, 0);
        title.setLayoutParams(titleLp);
        root.addView(title);

        TextView subtitle = label("Меню запуска с телефона\nXiaomi Mi 9T (davinci)", 16, MUT, false);
        subtitle.setLayoutParams(margins(2, 0));
        root.addView(subtitle);

        // Card: status
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(18), dp(16), dp(18), dp(16));
        card.setBackground(rounded(PANEL, STROKE, 18));
        card.setLayoutParams(margins(24, 0));

        TextView cardTitle = monoLabel("СОСТОЯНИЕ СИСТЕМЫ", 11, MUT2);
        cardTitle.setLetterSpacing(0.14f);
        card.addView(cardTitle);

        StatusRow r1 = statusRow(card);
        dotPartition = r1.dot;
        textPartition = r1.text;
        StatusRow r2 = statusRow(card);
        dotFiles = r2.dot;
        textFiles = r2.text;
        StatusRow r3 = statusRow(card);
        dotRoot = r3.dot;
        textRoot = r3.text;

        root.addView(card);

        Button reboot = bigButton("Перезагрузить в fastboot", true, new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                rebootToFastboot();
            }
        });
        reboot.setLayoutParams(margins(22, 0));
        root.addView(reboot);

        TextView hint = label("Нужен root (Magisk). После перезагрузки подключи телефон "
                + "к компьютеру и нажми запуск в десктопном приложении mi9t-hackios.", 12, MUT2, false);
        hint.setLayoutParams(margins(8, 0));
        root.addView(hint);

        Button refresh = bigButton("Обновить статус", false, new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                refreshStatus();
            }
        });
        refresh.setLayoutParams(margins(16, 0));
        root.addView(refresh);

        Button howto = bigButton("Как запустить iOS — инструкция", false, new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                showHowto();
            }
        });
        howto.setLayoutParams(margins(12, 0));
        root.addView(howto);

        Button site = bigButton("Сайт проекта", false, new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                openUrl("https://flinchiks6.github.io/mi9t-hackios/");
            }
        });
        site.setLayoutParams(margins(12, 0));
        root.addView(site);

        Button telegram = bigButton("Telegram проекта", false, new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                openUrl("https://t.me/oosexgangdevs");
            }
        });
        telegram.setLayoutParams(margins(12, 0));
        root.addView(telegram);

        TextView footer = label("Честно о границах: финальную загрузку iOS в RAM выполняет "
                + "компьютер (fastboot boot) — телефон сам себе эту команду дать не может. "
                + "Это меню готовит телефон и показывает состояние одной кнопкой на самом устройстве.", 12, MUT2, false);
        footer.setLayoutParams(margins(20, 0));
        root.addView(footer);

        return scroll;
    }

    // ---------- status checks ----------

    private void setRow(TextView dot, TextView text, boolean ok, String message) {
        dot.setTextColor(ok ? WHITE : MUT2);
        text.setText(message);
    }

    private void refreshStatus() {
        // Partition darwin: /dev/block/by-name/darwin or sysfs size (no root needed).
        String size = readPartitionSizeGib();
        boolean hasByName = new File("/dev/block/by-name/darwin").exists();
        if (hasByName || size != null) {
            setRow(dotPartition, textPartition, true,
                    "Раздел darwin найден" + (size != null ? " \u00B7 " + size : ""));
        } else {
            setRow(dotPartition, textPartition, false,
                    "Раздел darwin не найден — iOS ещё не установлена");
        }

        // Launch files in shared storage folder Hakios (pushed by the PC app).
        String filesMsg = launchFilesSummary();
        setRow(dotFiles, textFiles, filesMsg.startsWith("3 из 3"), filesMsg);

        // Root: checked in a thread because su may prompt/wait.
        setRow(dotRoot, textRoot, false, "Root: проверяю\u2026");
        new Thread(new Runnable() {
            @Override
            public void run() {
                boolean root = hasRoot();
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        setRow(dotRoot, textRoot, root,
                                root ? "Root есть — перезагрузка в fastboot доступна"
                                        : "Root нет — кнопка fastboot не сработает (нужен Magisk)");
                    }
                });
            }
        }).start();
    }

    private String readPartitionSizeGib() {
        try {
            long sectors = readLong(new File("/sys/block/sda/sda33/size"));
            if (sectors <= 0) {
                return null;
            }
            double gib = sectors * 512.0 / 1073741824.0;
            return String.format(java.util.Locale.US, "%.1f ГиБ", gib);
        } catch (Exception e) {
            return null;
        }
    }

    private long readLong(File f) throws Exception {
        BufferedReader br = new BufferedReader(new FileReader(f));
        try {
            String line = br.readLine();
            if (line == null) {
                return -1;
            }
            return Long.parseLong(line.trim());
        } finally {
            br.close();
        }
    }

    private File launchDir() {
        File a = new File("/sdcard/Hakios");
        if (a.exists()) {
            return a;
        }
        File b = new File(Environment.getExternalStorageDirectory(), "Hakios");
        return b;
    }

    private String launchFilesSummary() {
        File dir = launchDir();
        if (dir == null || !dir.exists()) {
            return "Файлы запуска не найдены (/sdcard/Hakios) — их положит приложение на ПК";
        }
        String[][] groups = {
                {"загрузчик", "loader-davinci.efi", "loader.efi"},
                {"ядро", "mach.development.bcm2837", "mach.kernel"},
                {"ramdisk", "flashboot.apfs"},
        };
        int found = 0;
        StringBuilder sb = new StringBuilder("Файлы запуска: ");
        for (int i = 0; i < groups.length; i++) {
            boolean ok = false;
            for (int j = 1; j < groups[i].length; j++) {
                if (new File(dir, groups[i][j]).exists()) {
                    ok = true;
                    break;
                }
            }
            if (ok) {
                found++;
            }
            if (i > 0) {
                sb.append(" \u00B7 ");
            }
            sb.append(groups[i][0]).append(ok ? " \u2713" : " \u2014");
        }
        return found + " из 3 \u00B7 " + sb.toString();
    }

    // ---------- actions ----------

    private boolean hasRoot() {
        try {
            Process p = new ProcessBuilder("su", "-c", "id")
                    .redirectErrorStream(true).start();
            String out = readAll(p);
            boolean done = p.waitFor(10, TimeUnit.SECONDS);
            if (!done) {
                p.destroy();
                return false;
            }
            return p.exitValue() == 0 && out.contains("uid=0");
        } catch (Exception e) {
            return false;
        }
    }

    private void rebootToFastboot() {
        new Thread(new Runnable() {
            @Override
            public void run() {
                boolean ok = false;
                try {
                    Process p = new ProcessBuilder("su", "-c", "reboot bootloader")
                            .redirectErrorStream(true).start();
                    readAll(p);
                    ok = p.waitFor(15, TimeUnit.SECONDS);
                } catch (Exception e) {
                    ok = false;
                }
                final boolean done = ok;
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        if (!done) {
                            new AlertDialog.Builder(MainActivity.this)
                                    .setTitle("Не удалось перезагрузиться")
                                    .setMessage("Для перезагрузки в fastboot нужен root (Magisk). "
                                            + "Подтверди запрос root в Magisk и попробуй ещё раз — "
                                            + "или перезагрузи телефон в fastboot кнопками: "
                                            + "выключенный телефон, питание + громкость вниз.")
                                    .setPositiveButton("Понятно", null)
                                    .show();
                        }
                    }
                });
            }
        }).start();
    }

    private String readAll(Process p) throws Exception {
        StringBuilder sb = new StringBuilder();
        BufferedReader br = new BufferedReader(new InputStreamReader(p.getInputStream()));
        String line;
        while ((line = br.readLine()) != null) {
            sb.append(line).append('\n');
        }
        br.close();
        return sb.toString();
    }

    private void openUrl(String url) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
        } catch (Exception e) {
            new AlertDialog.Builder(this)
                    .setTitle("Не открывается")
                    .setMessage("Браузера для ссылки не нашлось: " + url)
                    .setPositiveButton("Понятно", null)
                    .show();
        }
    }

    private void showHowto() {
        String text =
                "Запуск iOS 27 с телефона — по шагам:\n\n"
                + "1. Убедись, что статус выше зелёный по смыслу: раздел darwin найден, "
                + "а система записана (это делается один раз с компьютера, см. гайд).\n\n"
                + "2. Нажми «Перезагрузить в fastboot» (нужен root) или перезагрузи "
                + "телефон в fastboot кнопками: выключенный телефон — питание + громкость вниз.\n\n"
                + "3. Подключи телефон кабелем к компьютеру (для запуска надёжнее USB 2.0).\n\n"
                + "4. На компьютере открой приложение mi9t-hackios и нажми запуск iOS "
                + "(или выполни команду из гайда). Компьютер загрузит iOS в память телефона.\n\n"
                + "5. По окончании сессии (15 минут, час или вручную) телефон сам "
                + "вернётся в Android.\n\n"
                + "Почему без компьютера никак: загрузка в RAM делается командой "
                + "fastboot boot, которую телефону может дать только внешний хост. "
                + "Подробно — в документации проекта, раздел «Что работает».";
        new AlertDialog.Builder(this)
                .setTitle("Как запустить iOS")
                .setMessage(text)
                .setPositiveButton("Понятно", null)
                .show();
    }
}
