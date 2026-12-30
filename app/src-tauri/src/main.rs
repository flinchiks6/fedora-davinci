// mi9t-hackios — тонкая оболочка: выполняет shell-команды установщика и стримит лог в UI.
// Linux: напрямую через bash. Windows: через WSL2 (bash внутри дистрибутива Ubuntu).
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};

use tauri::{AppHandle, Emitter};

/// Программа и префиксные аргументы интерпретатора.
fn runner() -> (String, Vec<String>) {
    #[cfg(target_os = "windows")]
    {
        // Дефолтный дистрибутив WSL (обычно Ubuntu). Скрипты рассчитаны на домашний каталог Linux.
        ("wsl".to_string(), vec!["--".to_string(), "bash".to_string(), "-lc".to_string()])
    }
    #[cfg(not(target_os = "windows"))]
    {
        ("bash".to_string(), vec!["-lc".to_string()])
    }
}

fn spawn_shell(script: &str) -> Result<std::process::Child, String> {
    let (prog, pre) = runner();
    // stderr сливается в stdout группировкой { …; } 2>&1: один поток лога в UI,
    // предупреждения установщика (warn >&2) не теряются. Код выхода — последней команды.
    let merged = format!("{{ {script}\n}} 2>&1; exit_code=$?; echo \"__MI9T_EXIT__=$exit_code\"; exit $exit_code");
    Command::new(&prog)
        .args(&pre)
        .arg(&merged)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("не удалось запустить {prog}: {e}"))
}

/// Запуск команды со стримингом строк в событие `log`. Возвращает код выхода.
#[tauri::command]
async fn run_shell(app: AppHandle, script: String) -> Result<i32, String> {
    let mut child = spawn_shell(&script)?;
    let stdout = child.stdout.take().ok_or("нет stdout")?;
    let app2 = app.clone();
    let reader = BufReader::new(stdout);
    let join = std::thread::spawn(move || {
        for line in reader.lines() {
            match line {
                Ok(l) => {
                    let _ = app2.emit("log", l);
                }
                Err(_) => break,
            }
        }
    });
    let status = child.wait().map_err(|e| e.to_string())?;
    let _ = join.join();
    Ok(status.code().unwrap_or(-1))
}

/// Запуск с захватом вывода целиком (для коротких проверок вроде adb devices).
#[tauri::command]
async fn run_shell_capture(script: String) -> Result<String, String> {
    let mut child = spawn_shell(&script)?;
    let mut out = String::new();
    if let Some(stdout) = child.stdout.take() {
        let reader = BufReader::new(stdout);
        for line in reader.lines() {
            if let Ok(l) = line {
                out.push_str(&l);
                out.push('\n');
            }
        }
    }
    let _ = child.wait();
    Ok(out)
}

/// Платформа хоста для UI («linux x86_64» / «windows x86_64 · WSL2»).
#[tauri::command]
fn host_info() -> String {
    let os = std::env::consts::OS;
    let arch = std::env::consts::ARCH;
    if os == "windows" {
        format!("Windows {arch} · WSL2")
    } else {
        format!("{os} {arch}")
    }
}

/// Команда оболочки самого хоста (не WSL): Windows — cmd, Linux — bash.
/// Нужно для первичной настройки Windows: проверить/поставить WSL2.
#[tauri::command]
async fn run_native(script: String) -> Result<String, String> {
    #[cfg(target_os = "windows")]
    let mut cmd = {
        let mut c = Command::new("cmd");
        c.args(["/C", &script]);
        c
    };
    #[cfg(not(target_os = "windows"))]
    let mut cmd = {
        let mut c = Command::new("bash");
        c.args(["-lc", &script]);
        c
    };
    let out = cmd.output().map_err(|e| e.to_string())?;
    let mut s = String::from_utf8_lossy(&out.stdout).to_string();
    s.push_str(&String::from_utf8_lossy(&out.stderr));
    Ok(s)
}

/// Состояние WSL на Windows («установлена ли Ubuntu»). На Linux — заглушка.
#[tauri::command]
async fn wsl_status() -> Result<String, String> {
    #[cfg(target_os = "windows")]
    {
        run_native("wsl --status 2>&1 & wsl -l -q 2>&1".to_string()).await
    }
    #[cfg(not(target_os = "windows"))]
    {
        Ok("linux".to_string())
    }
}

fn main() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![run_shell, run_shell_capture, host_info, run_native, wsl_status])
        .run(tauri::generate_context!())
        .expect("ошибка запуска приложения mi9t-hackios");
}
