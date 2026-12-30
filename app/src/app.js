/* mi9t-hackios — мастер для новичков: один шаг — одна задача — одна кнопка.
   Браузер без Tauri: демо-режим (имитация логов). В приложении: команды уходят в Rust run_shell. */
(function () {
  "use strict";
  const $ = (s) => document.querySelector(s);
  const $$ = (s) => Array.from(document.querySelectorAll(s));
  const T = window.__TAURI__ || null;
  const DEMO = !(T && T.core && T.core.invoke);
  if (DEMO) $("#demoChip").hidden = false;

  const logEl = $("#log");
  const barWrap = $("#progressWrap"), bar = $("#progressBar"), barLabel = $("#progressLabel");
  const STEP_NAMES = ["Подготовка", "Телефон", "Сборка", "Раздел на телефоне", "Запись системы", "Первый запуск"];
  let busy = false, currentStep = 1, logPulse = 0;

  let doneSet = new Set();
  let flags = { adb: false, fw: false, recon: false, gptbuild: false, plan: false, su: false };
  try {
    doneSet = new Set(JSON.parse(localStorage.getItem("mi9t.done") || "[]"));
    Object.assign(flags, JSON.parse(localStorage.getItem("mi9t.flags") || "{}"));
  } catch (e) { /* ignore */ }
  function save() {
    try {
      localStorage.setItem("mi9t.done", JSON.stringify(Array.from(doneSet)));
      localStorage.setItem("mi9t.flags", JSON.stringify(flags));
    } catch (e) { /* ignore */ }
  }

  // ---------- журнал (свёрнут по умолчанию: новичка не пугаем) ----------
  const logbox = $("#logbox"), logBody = $("#logBody"), logBadge = $("#logBadge");
  function logOpen() { return logbox.classList.contains("open"); }
  function setLogOpen(open) {
    logbox.classList.toggle("open", open);
    logBody.hidden = !open;
    $("#btnLogToggle").setAttribute("aria-expanded", String(open));
    if (open) { logPulse = 0; logBadge.hidden = true; logEl.scrollTop = logEl.scrollHeight; }
  }
  $("#btnLogToggle").addEventListener("click", () => setLogOpen(!logOpen()));
  $("#btnClearLog").addEventListener("click", () => { logEl.innerHTML = ""; });
  function logLine(text, cls) {
    const span = document.createElement("span");
    if (cls) span.className = cls;
    span.textContent = text + "\n";
    logEl.appendChild(span);
    if (logOpen()) logEl.scrollTop = logEl.scrollHeight;
    else { logPulse++; logBadge.textContent = logPulse > 99 ? "99+" : String(logPulse); logBadge.hidden = false; }
  }
  function openLogOnError() { if (!logOpen()) setLogOpen(true); }

  // ---------- мастер: навигация ----------
  function refreshSegments() {
    $$("#segments span").forEach((s, i) => {
      const n = i + 1;
      s.classList.toggle("on", n === currentStep);
      s.classList.toggle("done", doneSet.has(n) && n !== currentStep);
    });
    $("#wizStepName").textContent = "Шаг " + currentStep + " · " + STEP_NAMES[currentStep - 1];
    $("#btnBack").disabled = currentStep === 1;
  }
  function gotoStep(n) {
    currentStep = Math.min(6, Math.max(1, n));
    $$(".step-panel").forEach((p) => { p.hidden = +p.dataset.panel !== currentStep; });
    refreshSegments();
    $(".wizard").scrollTop = 0;
  }
  $("#btnBack").addEventListener("click", () => gotoStep(currentStep - 1));
  [1, 2, 3, 4, 5].forEach((n) => {
    const b = $("#btnNext" + n);
    if (b) b.addEventListener("click", () => gotoStep(n + 1));
  });
  function markDone(n) {
    doneSet.add(n); save(); refreshSegments();
    const nx = $("#btnNext" + n);
    if (nx) nx.hidden = false;
  }
  function applyGates() {
    $("#btnFw").disabled = !flags.adb;
    $("#btnGptBuild").disabled = !flags.recon;
    $("#btnGptWrite").disabled = !flags.gptbuild;
    $("#btnWrite").disabled = !flags.plan;
    if (flags.adb) { $("#dotAdb").classList.add("on"); $("#rowAdb").innerHTML = "Телефон: <b>подключён и виден</b>"; }
    if (flags.fw) { $("#dotFw").classList.add("on"); $("#rowFw").innerHTML = "Файлы железа: <b>стянуты с телефона</b>"; }
    if (flags.su) { $("#dotSu").classList.add("on"); $("#rowSu").innerHTML = "Подготовка телефона: <b>выполнена</b>"; }
    [1, 2, 3, 4, 5].forEach((n) => { if (doneSet.has(n)) { const nx = $("#btnNext" + n); if (nx) nx.hidden = false; } });
  }

  // ---------- confirm ----------
  let confirmResolve = null;
  function confirmAction(title, text) {
    $("#confirmTitle").textContent = title;
    $("#confirmText").textContent = text;
    $("#confirmBackdrop").hidden = false;
    return new Promise((res) => { confirmResolve = res; });
  }
  $("#confirmOk").addEventListener("click", () => { $("#confirmBackdrop").hidden = true; if (confirmResolve) confirmResolve(true); });
  $("#confirmCancel").addEventListener("click", () => { $("#confirmBackdrop").hidden = true; if (confirmResolve) confirmResolve(false); });

  // ---------- runner ----------
  if (!DEMO) T.event.listen("log", (e) => logLine(String(e.payload)));
  const DEMO_LOGS = {
    env: ["[demo] зависимости установлены", "[demo] скачиваю ядро проекта и описание телефона", "[demo] ставлю theos и SDK Apple", "[demo] качаю прошивку iOS 27.2 с серверов Apple (~10 ГБ)…", "[demo] прошивка распакована", "Готово: компьютер подготовлен."],
    fw: ["[demo] телефон найден по adb", "[demo] стягиваю файлы графики и тача с телефона…", "[demo] все 6 файлов на месте"],
    build: ["[demo] скачиваю готовые ядро, загрузчик и графику из релиза", "[demo] собираю образы из твоего IPSW…", "[demo] flashboot.apfs готов", "[demo] system27-full.apfs готов (5.6 ГБ)"],
    recon: ["[demo] читаю карту разделов телефона (только чтение)", "cust (31): 1524224..1786367 — его не трогаем", "userdata (32): 1786368..15304698 — станет короче", "[demo] место для раздела darwin свободно"],
    gptbuild: ["32 userdata: новый конец 9013247 (27.6 ГиБ)", "33 darwin: 9013248..15304698 (24 ГиБ)", "GPT-NEW-OK — новая карта готова, в телефон ещё не записана"],
    plan: ["[demo] проверяю телефон: раздел, адреса, контрольные суммы…", "Всё совпало: можно записывать."],
    write: ["[demo] записываю систему в раздел телефона (~5 минут)…", "[demo] перечитываю и сверяю контрольную сумму…", "OK: система записана."],
    run: ["[demo] перевожу телефон в режим загрузки…", "[demo] загружаю систему в память телефона…", "[demo] iOS 27 запущена. В настоящем приложении здесь течёт живой журнал загрузки."],
  };
  function fakeRun(lines) {
    return new Promise((res) => {
      let i = 0;
      const tick = () => {
        if (i < lines.length) { logLine(lines[i], lines[i].startsWith("[demo]") ? "" : "ln-ok"); i++; setTimeout(tick, 380); }
        else res(true);
      };
      tick();
    });
  }
  async function runShell(script, label, demoKey) {
    if (busy) { logLine("подожди: предыдущее действие ещё выполняется", "ln-err"); openLogOnError(); return false; }
    logLine("$ " + script.split("\n")[0].slice(0, 110) + (script.includes("\n") ? " …" : ""), "ln-cmd");
    busy = true;
    barWrap.hidden = false; bar.classList.remove("done"); bar.style.width = "35%";
    barLabel.textContent = label || "работает…";
    $$(".btn").forEach((b) => { if (b.id !== "btnStop") b.disabled = true; });
    let ok = false;
    try {
      if (DEMO) {
        ok = await fakeRun(DEMO_LOGS[demoKey] || ["[demo] выполнено"]);
      } else {
        const code = await T.core.invoke("run_shell", { script });
        ok = code === 0;
        if (!ok) logLine("завершилось с кодом " + code + " — открой журнал и посмотри последние строки", "ln-err");
      }
    } catch (e) {
      logLine("ошибка запуска: " + e, "ln-err");
    }
    busy = false;
    $$(".btn").forEach((b) => { b.disabled = false; });
    applyGates();
    if (ok) { bar.classList.add("done"); barLabel.textContent = "готово"; logLine("OK", "ln-ok"); }
    else { openLogOnError(); barLabel.textContent = "ошибка — см. журнал"; }
    return ok;
  }

  // ---------- helpers: paths & shell builders ----------
  const repo = () => ($("#repoPath").value.trim() || "~/mi9t-hackios");
  const K = () => repo() + "/work/hakios-xnu-kernel-davinci";

  const GPT_BUILD_PY = String.raw`
import struct, uuid, binascii, os
BS=4096; LAST=15304703; NENT=33
def P(p): return os.path.expanduser(p)
h=open(P('~/gpt-head.bin'),'rb').read()
t=open(P('~/gpt-tail.bin'),'rb').read()
assert len(h)==6*BS and len(t)==5*BS
hdr=bytearray(h[BS:2*BS]); assert hdr[:8]==b'EFI PART'
hs=struct.unpack_from('<I',hdr,12)[0]
my,alt=struct.unpack_from('<QQ',hdr,24)
fu,lu=struct.unpack_from('<QQ',hdr,40)
elba,nent,esz=struct.unpack_from('<QII',hdr,72)
print('primary: MyLBA',my,'Alt',alt,'FirstUsable',fu,'LastUsable',lu,'entriesLBA',elba,'num',nent,'size',esz)
assert (my,alt,elba,nent,esz,fu)==(1,LAST,2,32,128,6)
assert h[3*BS:6*BS]==bytes(3*BS), 'LBA3-5 NOT EMPTY - abort'
bh_off=None
for i in range(5):
    if t[i*BS:i*BS+8]==b'EFI PART': bh_off=i*BS
assert bh_off is not None
bh=bytearray(t[bh_off:bh_off+BS])
b_my,b_alt=struct.unpack_from('<QQ',bh,24)
b_ents=struct.unpack_from('<Q',bh,72)[0]
assert (b_my,b_alt)==(LAST,1)
old_ent_blk=b_ents-15304699
assert t[old_ent_blk*BS:(old_ent_blk+1)*BS]==h[2*BS:3*BS], 'backup!=primary entries'
for i in range(5):
    if i not in (old_ent_blk, bh_off//BS):
        assert t[i*BS:(i+1)*BS]==bytes(BS), 'tail block not empty'
def name(e): return e[56:128].decode('utf-16-le','ignore').rstrip('\0')
ents=[bytearray(h[2*BS+i*128:2*BS+(i+1)*128]) for i in range(nent)]
assert name(ents[30])=='cust' and name(ents[31])=='userdata'
assert struct.unpack_from('<QQ',ents[30],32)==(1524224,1786367)
assert struct.unpack_from('<Q',ents[31],32)[0]==1786368
struct.pack_into('<Q',ents[31],40,9013247)
e=bytearray(128)
e[0:16]=uuid.UUID('7c3457ef-0000-11aa-aa11-00306543ecac').bytes_le
e[16:32]=uuid.UUID('4a311851-f8e0-4e0d-8875-8c9e3b88ad68').bytes_le
struct.pack_into('<QQ',e,32,9013248,15304698)
e[56:68]='darwin'.encode('utf-16-le')
ents.append(e); assert len(ents)==33
arr=b''.join(bytes(x) for x in ents).ljust(128*128,b'\0')
ecrc=binascii.crc32(arr[:33*128])&0xffffffff
nh=bytearray(hdr)
struct.pack_into('<Q',nh,48,15304698); struct.pack_into('<I',nh,80,NENT); struct.pack_into('<I',nh,88,ecrc)
struct.pack_into('<I',nh,16,0); struct.pack_into('<I',nh,16,binascii.crc32(bytes(nh[:hs]))&0xffffffff)
nbh=bytearray(bh)
struct.pack_into('<QQ',nbh,40,6,15304698); struct.pack_into('<Q',nbh,72,15304699)
struct.pack_into('<II',nbh,80,NENT,128); struct.pack_into('<I',nbh,88,ecrc)
struct.pack_into('<I',nbh,16,0); struct.pack_into('<I',nbh,16,binascii.crc32(bytes(nbh[:hs]))&0xffffffff)
open(P('~/gpt-head-new.bin'),'wb').write(h[0:BS]+bytes(nh)+arr)
open(P('~/gpt-tail-new.bin'),'wb').write(arr+bytes(nbh))
for i in (30,31,32):
    f,l=struct.unpack_from('<QQ',ents[i],32)
    print(i+1, name(ents[i]), f, l, round((l-f+1)*4096/1073741824,2), 'GiB')
print('GPT-NEW-OK')
`.trim();

  const GPT_PARSE_PY = String.raw`
import struct, os
d = open(os.path.expanduser('~/gpt-head.bin'),'rb').read()
h = 4096
assert d[h:h+8] == b'EFI PART', 'GPT header not found'
e_lba, n, esz = struct.unpack_from('<QII', d, h+72)
print('entries LBA', e_lba, 'count', n, 'entry size', esz)
for i in range(n):
    e = d[e_lba*4096+i*esz : e_lba*4096+(i+1)*esz]
    if e[:16] == b'\0'*16: continue
    first, last = struct.unpack_from('<QQ', e, 32)
    nm = e[56:128].decode('utf-16-le', 'ignore').rstrip('\0')
    print(i+1, 'first='+str(first), 'last='+str(last), 'name='+nm)
`.trim();

  // ---------- platform / connection ----------
  async function initPlatform() {
    let txt = "";
    if (!DEMO) { try { txt = await T.core.invoke("host_info"); } catch (e) { /* ignore */ } }
    if (!txt) {
      const ua = navigator.userAgent + " " + (navigator.platform || "");
      txt = /Win/i.test(ua) ? "Windows x64 · WSL2" : "Linux x64";
    }
    $("#platformChip").textContent = txt;
  }
  function setConn(on, text) {
    $("#connChip").classList.toggle("on", on);
    $("#connText").textContent = text;
  }

  // ---------- wiring ----------
  $("#btnEnv").addEventListener("click", async () => {
    if (await runShell("cd " + repo() + " && ./scripts/install.sh --skip-build", "подготовка компьютера", "env")) markDone(1);
  });

  $("#btnAdbCheck").addEventListener("click", async () => {
    if (DEMO) {
      flags.adb = true; save(); applyGates();
      setConn(true, "телефон: подключён");
      logLine("[demo] adb: телефон найден, можно стягивать файлы", "ln-ok");
      return;
    }
    logLine("$ adb devices; adb shell id", "ln-cmd");
    try {
      const out = String(await T.core.invoke("run_shell_capture", { script: "adb devices; adb shell id 2>&1 | head -2" }));
      logLine(out.trim());
      const lines = out.split("\n").filter(Boolean);
      const ok = lines.some((l) => /\t(device|recovery)$/.test(l.trim()));
      if (ok) {
        flags.adb = true; save(); applyGates();
        setConn(true, "телефон: подключён");
        logLine("OK: телефон виден. Теперь нажми большую кнопку ниже.", "ln-ok");
      } else {
        setConn(false, "телефон: не виден");
        logLine("Телефон не найден в нужном состоянии. В Android включи отладку по USB и разреши её на экране телефона, или оставь телефон в OrangeFox. Затем нажми «Проверить» ещё раз.", "ln-err");
        openLogOnError();
      }
    } catch (e) { logLine("ошибка: " + e, "ln-err"); openLogOnError(); }
  });

  $("#btnFw").addEventListener("click", async () => {
    const script =
      "FW=" + K() + "/firmware/davinci/fw; mkdir -p $FW; " +
      "for f in a630_sqe.fw a618_gmu.bin a615_zap.mdt a615_zap.b00 a615_zap.b01 a615_zap.b02; do adb exec-out cat /vendor/firmware/$f > $FW/$f; done; ls -lh $FW";
    if (await runShell(script, "стягиваю файлы с телефона", "fw")) {
      flags.fw = true; save(); applyGates(); markDone(2);
    }
  });

  $("#btnXblDump").addEventListener("click", () =>
    runShell('adb shell "dd if=/dev/block/bootdevice/by-name/xbl of=/tmp/xbl.img" && adb pull /tmp/xbl.img ~/xbl.img && ls -lh ~/xbl.img',
      "снимаю xbl с телефона", "fw"));

  $("#btnUefi").addEventListener("click", async () => {
    const x = $("#xblPath").value.trim();
    if (!DEMO && !x) { logLine("сначала укажи папку EXTRACT", "ln-err"); openLogOnError(); return; }
    if (await runShell("cd " + repo() + " && XBL_EXTRACT=" + (x || "~/xbl-extract") + " ./scripts/install.sh", "собираю UEFI", "build")) markDone(2);
  });

  $("#btnBuild").addEventListener("click", async () => {
    const mode = (document.querySelector('input[name="buildmode"]:checked') || {}).value || "prebuilt";
    const script = "cd " + repo() + " && ./scripts/install.sh" + (mode === "prebuilt" ? " --prebuilt" : "");
    if (await runShell(script, "сборка iOS", "build")) markDone(3);
  });

  $("#btnGptRecon").addEventListener("click", async () => {
    const script =
      'adb shell "dd if=/dev/block/sda of=/tmp/gpt-head.bin bs=4096 count=6; dd if=/dev/block/sda of=/tmp/gpt-tail.bin bs=4096 skip=15304699 count=5" && ' +
      "adb pull /tmp/gpt-head.bin ~/gpt-head.bin && adb pull /tmp/gpt-tail.bin ~/gpt-tail.bin && " +
      "python3 - <<'PYEOF'\n" + GPT_PARSE_PY + "\nPYEOF";
    if (await runShell(script, "читаю карту разделов", "recon")) { flags.recon = true; save(); applyGates(); }
  });

  $("#btnGptBuild").addEventListener("click", async () => {
    const script = "cat > ~/fixgpt.py <<'PYEOF'\n" + GPT_BUILD_PY + "\nPYEOF\npython3 ~/fixgpt.py";
    if (await runShell(script, "готовлю новую карту разделов (пока только на компьютере)", "gptbuild")) { flags.gptbuild = true; save(); applyGates(); }
  });

  $("#btnGptWrite").addEventListener("click", async () => {
    const ok = await confirmAction("Записать новую карту в телефон?",
      "Android станет короче, появится раздел darwin. Данные переформатируются следующим шагом в OrangeFox — бэкап должен лежать на флешке или ноутбуке. Телефон перезагрузится в recovery.");
    if (!ok) return;
    const script =
      "adb push ~/gpt-head-new.bin /tmp/gpt-head-new.bin && adb push ~/gpt-tail-new.bin /tmp/gpt-tail-new.bin && " +
      'adb shell "umount /data; umount /sdcard" && ' +
      'adb shell "dd if=/tmp/gpt-head-new.bin of=/dev/block/sda bs=4096 count=6" && ' +
      'adb shell "dd if=/tmp/gpt-tail-new.bin of=/dev/block/sda bs=4096 seek=15304699 count=5" && ' +
      'adb shell sync && adb reboot recovery';
    if (await runShell(script, "записываю карту разделов", "gptbuild")) markDone(4);
  });
  $("#btnRebootRecovery").addEventListener("click", () => runShell("adb reboot recovery", "перезагрузка в recovery", null));

  $("#btnSu").addEventListener("click", async () => {
    const script =
      "cat > /tmp/su <<'SUEOF'\n#!/system/bin/sh\nif [ \"$1\" = \"-c\" ]; then shift; exec /system/bin/sh -c \"$*\"; fi\nexec /system/bin/sh\nSUEOF\n" +
      'adb push /tmp/su /sbin/su && adb shell "chmod 755 /sbin/su; su -c id"';
    if (await runShell(script, "готовлю телефон", null)) { flags.su = true; save(); applyGates(); }
  });

  $("#btnJson").addEventListener("click", () => {
    const data = {
      lun: +$("#djLun").value, partition: +$("#djPart").value,
      first: +$("#djFirst").value, last: +$("#djLast").value,
      type: $("#djType").value.trim(), unique: $("#djUnique").value.trim(), node: $("#djNode").value.trim(),
    };
    const script = "mkdir -p " + K() + "/firmware/davinci && cat > " + K() + "/firmware/davinci/darwin.json <<'JSONEOF'\n" +
      JSON.stringify(data, null, 2) + "\nJSONEOF\ncat " + K() + "/firmware/davinci/darwin.json";
    runShell(script, "сохраняю параметры раздела", null);
  });

  $("#btnPlan").addEventListener("click", async () => {
    // darwin.json должен существовать до plan — сохраняем тихо перед проверкой
    const data = {
      lun: +$("#djLun").value, partition: +$("#djPart").value,
      first: +$("#djFirst").value, last: +$("#djLast").value,
      type: $("#djType").value.trim(), unique: $("#djUnique").value.trim(), node: $("#djNode").value.trim(),
    };
    const saveScript = "mkdir -p " + K() + "/firmware/davinci && cat > " + K() + "/firmware/davinci/darwin.json <<'JSONEOF'\n" +
      JSON.stringify(data, null, 2) + "\nJSONEOF";
    if (!DEMO) {
      try { await T.core.invoke("run_shell", { script: saveScript }); } catch (e) { logLine("не удалось сохранить darwin.json: " + e, "ln-err"); return; }
    }
    if (await runShell("cd " + K() + " && python3 darwin/tools/darwin-write.py plan ../ios27/system27-full.apfs 0", "проверка перед записью", "plan")) {
      flags.plan = true; save(); applyGates();
      logLine("Проверка пройдена. Теперь можно записывать — кнопка ниже.", "ln-ok");
    }
  });

  $("#btnWrite").addEventListener("click", async () => {
    const ok = await confirmAction("Записать iOS в раздел телефона?",
      "Запись займёт около 5 минут — не отключай кабель. Скрипт сверит телефон до и после записи по контрольной сумме. Android при этом не страдает.");
    if (!ok) return;
    if (await runShell("cd " + K() + " && DARWIN_WRITE=yes python3 darwin/tools/darwin-write.py write ../ios27/system27-full.apfs 0", "записываю iOS в телефон", "write")) markDone(5);
  });

  $("#btnRun").addEventListener("click", async () => {
    const secs = (document.querySelector('input[name="sess"]:checked') || {}).value || "900";
    const args = [];
    if ($("#runGpu").checked) args.push("gpu=1", "metal=1", "metal_procs=backboardd");
    if ($("#runSound").checked) args.push("adsp=1", "sound=3");
    if ($("#runTone").checked) args.push("audio_tone=1");
    const script = "adb reboot bootloader; sleep 4; cd " + K() + " && RUN_SECS=" + secs + " scripts/davinci.sh run" + (args.length ? " " + args.join(" ") : "");
    if (await runShell(script, "загружаю iOS 27", "run")) markDone(6);
  });
  $("#btnStop").addEventListener("click", () => {
    const script = "cd " + K() + " && ./bench stop";
    if (DEMO) { logLine("$ " + script, "ln-cmd"); logLine("[demo] сессия остановлена, телефон возвращается в Android", "ln-ok"); return; }
    logLine("$ " + script, "ln-cmd");
    T.core.invoke("run_shell", { script }).then((c) => logLine(c === 0 ? "сессия остановлена, телефон возвращается в Android" : "bench stop: код " + c, c === 0 ? "ln-ok" : "ln-err"))
      .catch((e) => logLine("ошибка: " + e, "ln-err"));
  });

  // ---------- boot ----------
  initPlatform();
  logLine(DEMO ? "Это демо в браузере: кнопки показывают, как всё будет работать." : "mi9t-hackios: готово. Идём по шагам сверху вниз.", "ln-ok");
  gotoStep(1);
  applyGates();
  refreshSegments();
})();
