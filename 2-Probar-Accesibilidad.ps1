param(
  [string]$Ocultar = 'visibility',
  [switch]$Guiado
)
# Prueba aislada de accesibilidad  (fixture ficticio, sin WhatsApp ni datos reales).
# Abre Chrome con un perfil temporal, lee la pagina con la API estandar de accesibilidad
# de Windows (UIA, la misma que usa NVDA) y escribe resultado-prueba.txt.

$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$resultado = Join-Path $dir 'resultado-prueba.txt'
$global:log = @()
function Log([string]$nivel, [string]$msg) {
  $linea = "[$nivel] $msg"
  $global:log += $linea
  Write-Host $linea
}

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class U32 {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
}
"@

function Get-ForegroundTitle {
  $h = [U32]::GetForegroundWindow()
  $sb = New-Object System.Text.StringBuilder 512
  [void][U32]::GetWindowText($h, $sb, 512)
  return $sb.ToString()
}

$ct = 'System.Windows.Automation.ControlType'
function Cond-NameType([System.Windows.Automation.ControlType]$tipo, [string]$nombre) {
  $c1 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, $tipo)
  $c2 = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $nombre)
  return New-Object System.Windows.Automation.AndCondition($c1, $c2)
}
function Find-El($padre, [System.Windows.Automation.ControlType]$tipo, [string]$nombre) {
  return $padre.FindFirst([System.Windows.Automation.TreeScope]::Descendants, (Cond-NameType $tipo $nombre))
}

# 1. Localizar Chrome
$rutas = @(
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
  "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
)
$chrome = $rutas | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { Log 'FAIL' 'No se encontro Chrome en las rutas habituales.'; $global:log | Set-Content $resultado -Encoding UTF8; exit 1 }
Log 'INFO' "Chrome: $chrome"

$fixture = Join-Path $dir 'fixture.html'
if (-not (Test-Path $fixture)) { Log 'FAIL' 'Falta fixture.html junto al script.'; $global:log | Set-Content $resultado -Encoding UTF8; exit 1 }
$url = 'file:///' + ($fixture -replace '\\','/') + '?ocultar=' + $Ocultar

$perfil = Join-Path $env:TEMP 'prueba-accesibilidad-perfil'
if (Test-Path $perfil) { Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue }

$proc = Start-Process $chrome -PassThru -ArgumentList @(
  "--user-data-dir=$perfil",
  '--force-renderer-accessibility',
  '--no-first-run',
  '--no-default-browser-check',
  '--new-window',
  $url
)
Log 'INFO' "Chrome abierto con perfil temporal (pid $($proc.Id)), modo de ocultacion: $Ocultar"

try {
  # 2. Esperar la ventana del fixture
  $ventana = $null
  $raiz = [System.Windows.Automation.AutomationElement]::RootElement
  $condClase = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ClassNameProperty, 'Chrome_WidgetWin_1')
  for ($i = 0; $i -lt 60 -and -not $ventana; $i++) {
    Start-Sleep -Milliseconds 500
    foreach ($w in $raiz.FindAll([System.Windows.Automation.TreeScope]::Children, $condClase)) {
      if ($w.Current.Name -like '*Prueba accesibilidad*') { $ventana = $w; break }
    }
  }
  if (-not $ventana) { Log 'FAIL' 'No aparecio la ventana del fixture en 30 s.'; throw 'stop' }

  # 3. Esperar el documento web
  $doc = $null
  for ($i = 0; $i -lt 40 -and -not $doc; $i++) {
    Start-Sleep -Milliseconds 500
    $doc = $ventana.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
      (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Document)))
  }
  if (-not $doc) { Log 'FAIL' 'La pagina no expuso documento accesible.'; throw 'stop' }

  # A. Lectura del arbol
  $grid  = Find-El $doc ([System.Windows.Automation.ControlType]::Grid)  'Lista de chats'
  if ($grid) { Log 'PASS' 'Lista de chats encontrada.' } else { Log 'FAIL' 'Lista de chats no encontrada.' }
  $chat = $doc.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Chat con Ana García, 2 mensajes no leídos')))
  if ($chat) { Log 'PASS' 'Fila de chat con nombre completo (incluye no leidos).' } else { Log 'FAIL' 'No se encontro la fila de Ana Garcia con su etiqueta completa.' }
  $lista = Find-El $doc ([System.Windows.Automation.ControlType]::List) 'Lista de mensajes'
  if ($lista) { Log 'PASS' 'Lista de mensajes encontrada.' } else { Log 'FAIL' 'Lista de mensajes no encontrada.' }
  $msg1 = $doc.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Ana García dice: Hola, ¿qué tal? 10:30')))
  if ($msg1) { Log 'PASS' 'Mensaje con emisor, texto y hora en su nombre accesible.' } else { Log 'FAIL' 'No se encontro el primer mensaje con su etiqueta completa.' }
  $composer = Find-El $doc ([System.Windows.Automation.ControlType]::Edit) 'Escribe un mensaje'
  if (-not $composer) { $composer = Find-El $doc ([System.Windows.Automation.ControlType]::Document) 'Escribe un mensaje' }
  if (-not $composer) {
    $cnd = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Escribe un mensaje')
    $composer = $doc.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cnd)
  }
  if ($composer) { Log 'PASS' ("Campo de escritura encontrado (tipo " + $composer.Current.ControlType.ProgrammaticName + ').') } else { Log 'FAIL' 'Campo de escritura no encontrado.' }
  $enviar = Find-El $doc ([System.Windows.Automation.ControlType]::Button) 'Enviar'
  if ($enviar) { Log 'PASS' 'Boton Enviar encontrado.' } else { Log 'FAIL' 'Boton Enviar no encontrado.' }

  if ($Guiado) { Log 'INFO' 'Modo guiado: NVDA deberia estar leyendo estos pasos; hay pausas entre ellos.' }

  # B. Menu en un paso (sin enfocar el mensaje antes)
  $chev = Find-El $doc ([System.Windows.Automation.ControlType]::Button) 'Abrir menú del mensaje'
  if (-not $chev) {
    Log 'FAIL' "Menu en un paso: el boton de opciones no esta en el arbol antes del foco (ocultacion por $Ocultar)."
  } else {
    try {
      $chev.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
      Start-Sleep -Milliseconds 600
      $menu = Find-El $doc ([System.Windows.Automation.ControlType]::Menu) 'Acciones del mensaje'
      if ($menu) {
        Log 'PASS' 'Menu en un paso: el boton estaba en el arbol y Invoke lo abrio.'
        $responder = Find-El $menu ([System.Windows.Automation.ControlType]::MenuItem) 'Responder'
        if ($responder) { $responder.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 300 }
      } else {
        Log 'FAIL' 'Menu en un paso: Invoke no abrio el menu.'
      }
    } catch { Log 'FAIL' ("Menu en un paso: error al invocar: " + $_.Exception.Message) }
  }

  # C. Dos pasos con foco: enfocar mensaje, comprobar ventana al frente, abrir menu
  if ($msg1) {
    $antes = Get-ForegroundTitle
    try { $msg1.SetFocus() } catch { Log 'FAIL' ("SetFocus en el mensaje fallo: " + $_.Exception.Message) }
    Start-Sleep -Milliseconds 800
    $despues = Get-ForegroundTitle
    if ($despues -ne $antes) {
      Log 'INFO' ("Al enfocar el mensaje la ventana al frente cambio de '" + $antes + "' a '" + $despues + "' (robo de foco: habria que devolverlo a la app nativa).")
    } else {
      Log 'PASS' 'Enfocar el mensaje no cambio la ventana al frente.'
    }
    if ($Guiado) { Log 'INFO' 'NVDA deberia haber anunciado: Ana Garcia dice: Hola, que tal? 10:30'; Start-Sleep -Seconds 5 }
    $chev2 = Find-El $doc ([System.Windows.Automation.ControlType]::Button) 'Abrir menú del mensaje'
    if (-not $chev2) {
      Log 'FAIL' 'Dos pasos: tras enfocar el mensaje el boton de opciones sigue sin estar en el arbol.'
    } else {
      try {
        $chev2.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 600
        $menu2 = Find-El $doc ([System.Windows.Automation.ControlType]::Menu) 'Acciones del mensaje'
        if ($menu2) { Log 'PASS' 'Dos pasos: foco en el mensaje + Invoke abrieron el menu.' } else { Log 'FAIL' 'Dos pasos: Invoke tras el foco no abrio el menu.' }
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        Start-Sleep -Milliseconds 600
        $menuGone = Find-El $doc ([System.Windows.Automation.ControlType]::Menu) 'Acciones del mensaje'
        if ($menuGone) { Log 'FAIL' 'Escape no cerro el menu.' } else { Log 'PASS' 'Escape cerro el menu.' }
        $foco = [System.Windows.Automation.AutomationElement]::FocusedElement
        if ($foco -and $foco.Current.Name -like '*Hola*') {
          Log 'PASS' 'Retorno de foco: tras Escape el foco volvio al mensaje.'
        } else {
          $nf = ''; if ($foco) { $nf = $foco.Current.Name }
          Log 'FAIL' ("Retorno de foco: tras Escape el foco esta en '" + $nf + "', no en el mensaje.")
        }
      } catch { Log 'FAIL' ("Dos pasos: error: " + $_.Exception.Message) }
    }
  }

  # D. Escritura en el campo (ValuePattern sobre contenteditable)
  if ($composer) {
    $vp = $null
    try { $vp = $composer.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern) } catch {}
    if ($vp) {
      try {
        $vp.SetValue('mensaje de prueba')
        Start-Sleep -Milliseconds 400
        $v = $vp.Current.Value
        if ($v -eq 'mensaje de prueba') { Log 'PASS' 'ValuePattern.SetValue escribe en el campo de texto.' }
        else { Log 'FAIL' ("ValuePattern.SetValue no dejo el texto esperado (quedo '" + $v + "').") }
      } catch { Log 'FAIL' ("ValuePattern.SetValue lanzo error: " + $_.Exception.Message) }
    } else {
      Log 'FAIL' 'ValuePattern no disponible en el campo: habria que escribir con portapapeles + pegar.'
    }
  }
}
finally {
  try { if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force } } catch {}
  Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue
  $global:log | Set-Content $resultado -Encoding UTF8
  Write-Host ''
  Write-Host "Resultado guardado en: $resultado"
}
