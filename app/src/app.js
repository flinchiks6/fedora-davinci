/* mi9t-hackios — GUI-установщик.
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
  let busy = false, currentStep = 1;

  function logLine(text, cls) {
    const span = document.createElement("span");
    if (cls) span.className = cls;
    span.textContent = text + "\n";
    logEl.appendChild(span);
    logEl.scrollTop = logEl.scrollHeight;
  }
  function setBusy(on, label) {
    busy = on;
    barWrap.hidden = !on && !bar.classList.contains("done");
    if (on) { bar.classList.remove("done"); bar.style.width = "35%"; barLabel.textContent = label || "работает…"; }
    $$(".btn").forEach((b) => { if (b.id !== "btnStop") b.disabled = on; });
  }
  function finishBusy(ok) {
    setBusy(false);
    if (ok) { bar.classList.add("done"); barWrap.hidden = false; barLabel.textContent = "готово"; }
  }
  function markDone(n) {
    const b = document.querySelector('.step[data-step="' + n + '"] .num');
    const step = document.querySelector('.step[data-step="' + n + '"]');
    if (b && step && !step.classList.contains("is-done")) { b.innerHTML = "<span>" + n + "</span>"; step.classList.add("is-done"); }
  }
  function gotoStep(n) {
    currentStep = n;
    $$(".step").forEach((s) => s.classList.toggle("is-active", +s.dataset.step === n));
    $$(".step-panel").forEach((p) => { p.hidden = +p.dataset.panel !== n; });
  }
  $$(".step").forEach((s) => s.addEventListener("click", () => gotoStep(+s.dataset.step)));
  $("#btnClearLog").addEventListener("click", () => { logEl.innerHTML = ""; });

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
  if (!DEMO) {
    T.event.listen("log", (e) => logLine(String(e.payload)));
  }
  const DEMO_LOGS = {
    env: ["[demo] зависимости: pacman/apt пакеты установлены", "[demo] клонирую ядро и пакет устройства в work/", "[demo] theos + iPhoneOS16.5.sdk готовы", "[demo] качаю IPSW iOS 27.2 с updates.cdn-apple.com (~10 ГБ)…", "[demo] IPSW распакован в work/ios27/", "[demo] окружение готово"],
    fw: ["[demo] adb: устройство найдено", "[demo] a630_sqe.fw … ok", "[demo] a618_gmu.bin … ok", "[demo] a615_zap.mdt/b00/b01/b02 … ok", "[demo] конфиг тача goodix … ok"],
    build: ["[demo] ядро Darwin 27: mach.development.bcm2837 собран", "[demo] loader-davinci.efi готов", "[demo] inj26: образы пропатчены", "[demo] Metal (Adreno 618) собран", "[demo] flashboot.apfs собран", "[demo] system27-full.apfs собран (5.6 ГБ)"],
    recon: ["[demo] GPT: cust #31 1524224..1786367 · userdata #32 1786368..15304698", "[demo] диапазон darwin с cust не пересекается"],
    gptbuild: ["31 cust 1524224 1786367 1.00 GiB", "32 userdata 1786368 9013247 27.57 GiB", "33 darwin 9013248 15304698 24.00 GiB", "GPT-NEW-OK"],
    plan: ["darwin-write: plan: system27-full.apfs (1371965 blocks, sha256 …) at darwin blocks 0..1371964; darwin is /dev/block/sda33, entry 33 of logical unit 0, LBA 9013248..15304698", "[demo] plan сошёлся с телефоном полностью"],
    run: ["[demo] bench: телефон в fastboot, заливаю loader и ядро в RAM…", "[demo] iOS 27 грузится с раздела darwin", "[demo] (в приложении здесь течёт живой лог загрузки; завершение — кнопка «Остановить сессию»)"],
  };
  function fakeRun(lines, done) {
    let i = 0;
    const tick = () => {
      if (i < lines.length) { logLine(lines[i], lines[i].startsWith("[demo]") ? "" : "ln-ok"); i++; setTimeout(tick, 420); }
      else done(true);
    };
    tick();
  }
  async function runShell(script, label, demoKey, stepDone) {
    if (busy && label !== "stop") { logLine("уже выполняется другая операция", "ln-err"); return; }
    logLine("$ " + script.split("\n")[0].slice(0, 110) + (script.includes("\n") ? " …" : ""), "ln-cmd");
    const wasBusy = busy;
    setBusy(true, label);
    try {
      if (DEMO) {
        await new Promise((res) => fakeRun(DEMO_LOGS[demoKey] || ["[demo] выполнено"], res));
      } else {
        const code = await T.core.invoke("run_shell", { script });
        if (code !== 0) { logLine("завершилось с кодом " + code, "ln-err"); finishBusy(false); return; }
      }
      logLine("OK", "ln-ok");
      if (stepDone) markDone(stepDone);
      finishBusy(true);
    } catch (e) {
      logLine("ошибка запуска: " + e, "ln-err");
      finishBusy(false);
    } finally {
      if (!wasBusy) busy = false;
    }
  }

  // ---------- helpers: paths & shell builders ----------
  const repo = () => ($("#repoPath").value.trim() || "~/mi9t-hackios");
  const K = () => repo() + "/work/hakios-xnu-kernel-davinci";
  const IOSD = () => repo() + "/work/ios27";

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
import struct, uuid, os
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
    let txt;
    if (!DEMO) {
      try { txt = await T.core.invoke("host_info"); } catch (e) { txt = ""; }
    }
    if (!txt) {
      const ua = navigator.userAgent + " " + (navigator.platform || "");
      txt = /Win/i.test(ua) ? "Windows x64 · WSL2" : "Linux x64";
    }
    $("#platformChip").textContent = txt;
    $("#sideNote").style.display = /Win|WSL/i.test(txt) ? "" : "none";
  }
  function setConn(on, text) {
    $("#connChip").classList.toggle("on", on);
    $("#connText").textContent = text;
  }

  // ---------- wiring ----------
  $("#btnEnv").addEventListener("click", () =>
    runShell("cd " + repo() + " && ./scripts/install.sh --skip-build", "окружение", "env", 1));

  $("#btnAdbCheck").addEventListener("click", async () => {
    if (DEMO) { setConn(true, "adb: устройство (демо)"); logLine("[demo] adb devices: устройство, recovery нет", "ln-ok"); return; }
    logLine("$ adb devices; adb shell id", "ln-cmd");
    try {
      const out = await T.core.invoke("run_shell_capture", { script: "adb devices; adb shell id 2>&1 | head -2" });
      logLine(String(out));
      const ok = /device|recovery/.test(String(out)) && /device/.test(String(out).split("\n")[1] || "");
      setConn(ok, ok ? "adb: подключён" : "adb: не в нужном состоянии");
    } catch (e) { logLine("ошибка: " + e, "ln-err"); setConn(false, "adb: ошибка"); }
  });

  $("#btnFw").addEventListener("click", () => {
    const script =
      "FW=" + K() + "/firmware/davinci/fw; mkdir -p $FW; " +
      "for f in a630_sqe.fw a618_gmu.bin a615_zap.mdt a615_zap.b00 a615_zap.b01 a615_zap.b02; do adb exec-out cat /vendor/firmware/$f > $FW/$f; done; ls -lh $FW";
    runShell(script, "прошивки с телефона", "fw", 2);
  });

  $("#btnXblDump").addEventListener("click", () =>
    runShell('adb shell "dd if=/dev/block/bootdevice/by-name/xbl of=/tmp/xbl.img" && adb pull /tmp/xbl.img ~/xbl.img && ls -lh ~/xbl.img',
      "дамп xbl", "fw", null));

  $("#btnUefi").addEventListener("click", () => {
    const x = $("#xblPath").value.trim();
    if (!DEMO && !x) { logLine("укажи папку EXTRACT (вывод UEFIReader)", "ln-err"); return; }
    runShell("cd " + repo() + " && XBL_EXTRACT=" + (x || "~/xbl-extract") + " ./scripts/install.sh", "UEFI и установка", "build", 2);
  });

  $("#btnBuild").addEventListener("click", () => {
    const pre = $("#optPrebuilt").checked ? " --prebuilt" : "";
    runShell("cd " + repo() + " && ./scripts/install.sh" + pre, "сборка", "build", 3);
  });

  $("#btnGptRecon").addEventListener("click", () => {
    const script =
      'adb shell "dd if=/dev/block/sda of=/tmp/gpt-head.bin bs=4096 count=6; dd if=/dev/block/sda of=/tmp/gpt-tail.bin bs=4096 skip=15304699 count=5" && ' +
      "adb pull /tmp/gpt-head.bin ~/gpt-head.bin && adb pull /tmp/gpt-tail.bin ~/gpt-tail.bin && " +
      "python3 - <<'PYEOF'\n" + GPT_PARSE_PY + "\nPYEOF";
    runShell(script, "разбор GPT", "recon", null);
  });

  $("#btnGptBuild").addEventListener("click", () => {
    const script = "cat > ~/fixgpt.py <<'PYEOF'\n" + GPT_BUILD_PY + "\nPYEOF\npython3 ~/fixgpt.py";
    runShell(script, "сборка новой GPT", "gptbuild", 4);
  });

  $("#btnGptWrite").addEventListener("click", async () => {
    const ok = await confirmAction("Записать GPT в телефон?",
      "userdata будет ужата, появится раздел darwin. Данные на /data переформатируются следующим шагом в OrangeFox. Убедись, что бэкап лежит вне телефона (флешка/ноутбук).");
    if (!ok) return;
    const script =
      "adb push ~/gpt-head-new.bin /tmp/gpt-head-new.bin && adb push ~/gpt-tail-new.bin /tmp/gpt-tail-new.bin && " +
      'adb shell "umount /data; umount /sdcard" && ' +
      'adb shell "dd if=/tmp/gpt-head-new.bin of=/dev/block/sda bs=4096 count=6" && ' +
      'adb shell "dd if=/tmp/gpt-tail-new.bin of=/dev/block/sda bs=4096 seek=15304699 count=5" && ' +
      'adb shell sync && adb reboot recovery';
    runShell(script, "запись GPT", "gptbuild", 4);
  });
  $("#btnRebootRecovery").addEventListener("click", () => runShell("adb reboot recovery", "recovery", null, null));

  $("#btnJson").addEventListener("click", () => {
    const data = {
      lun: +$("#djLun").value, partition: +$("#djPart").value,
      first: +$("#djFirst").value, last: +$("#djLast").value,
      type: $("#djType").value.trim(), unique: $("#djUnique").value.trim(), node: $("#djNode").value.trim(),
    };
    const script = "mkdir -p " + K() + "/firmware/davinci && cat > " + K() + "/firmware/davinci/darwin.json <<'JSONEOF'\n" +
      JSON.stringify(data, null, 2) + "\nJSONEOF\ncat " + K() + "/firmware/davinci/darwin.json";
    runShell(script, "darwin.json", null, 5);
  });

  $("#btnSu").addEventListener("click", () => {
    const script =
      "cat > /tmp/su <<'SUEOF'\n#!/system/bin/sh\nif [ \"$1\" = \"-c\" ]; then shift; exec /system/bin/sh -c \"$*\"; fi\nexec /system/bin/sh\nSUEOF\n" +
      'adb push /tmp/su /sbin/su && adb shell "chmod 755 /sbin/su; su -c id"';
    runShell(script, "su-шим", null, null);
  });

  $("#btnPlan").addEventListener("click", () =>
    runShell("cd " + K() + " && python3 darwin/tools/darwin-write.py plan ../ios27/system27-full.apfs 0", "plan записи", "plan", 5));

  $("#btnWrite").addEventListener("click", async () => {
    const ok = await confirmAction("Записать систему в darwin?",
      "Будет записано ~5.6 ГБ в раздел darwin этого телефона. Скрипт сначала сверит GPT и sha256, после записи перечитает раздел и сверит контрольную сумму. Во время записи не отключай USB.");
    if (!ok) return;
    runShell("cd " + K() + " && DARWIN_WRITE=yes python3 darwin/tools/darwin-write.py write ../ios27/system27-full.apfs 0", "запись системы", "plan", 5);
  });

  $("#btnRun").addEventListener("click", () => {
    const secs = (document.querySelector('input[name="sess"]:checked') || {}).value || "900";
    const args = [];
    if ($("#runGpu").checked) args.push("gpu=1", "metal=1", "metal_procs=backboardd");
    if ($("#runSound").checked) args.push("adsp=1", "sound=3");
    if ($("#runTone").checked) args.push("audio_tone=1");
    const script = "cd " + K() + " && RUN_SECS=" + secs + " scripts/davinci.sh run" + (args.length ? " " + args.join(" ") : "");
    runShell(script, "сессия iOS 27", "run", 6);
  });
  $("#btnStop").addEventListener("click", () => {
    const script = "cd " + K() + " && ./bench stop";
    if (DEMO) { logLine("$ " + script, "ln-cmd"); logLine("[demo] сессия остановлена, телефон возвращается в Android", "ln-ok"); return; }
    T.core.invoke("run_shell", { script }).then((c) => logLine("bench stop: код " + c, c === 0 ? "ln-ok" : "ln-err"))
      .catch((e) => logLine("ошибка: " + e, "ln-err"));
  });

  // ---------- boot ----------
  initPlatform();
  logLine(DEMO ? "Браузерный предпросмотр приложения (демо-режим)." : "mi9t-hackios: готово к работе.", "ln-ok");
  logLine("В приложении все кнопки выполняют те же команды, что в docs/BUILD-27.md.", "");
  gotoStep(1);
})();
