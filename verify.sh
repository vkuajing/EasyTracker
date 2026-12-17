#!/bin/bash
set -eu
sdk="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk}"
if [ ! -d "$sdk" ]; then sdk="$(xcrun --sdk macosx --show-sdk-path)"; fi
cd "$(dirname "$0")"
tmp=$(mktemp -d)
cat > "$tmp/Test.swift" <<'SWIFT'
import SwiftUI
@main struct Check {
 @MainActor static func main() async throws {
 let p=Panel.shared
 let sample=try Data(contentsOf:URL(fileURLWithPath:"InitialMappings.json"))
 CFPreferencesSetAppValue("mappings" as CFString,sample as CFData,domain as CFString)
 CFPreferencesAppSynchronize(domain as CFString)
 p.reload()
 precondition(p.maps.count==5)
 p.system=["4-up":"调度中心"]
 p.running=true
 func gesture(_ n:Int,_ x:Float,_ y:Float,_ dt:Double=0.18) {
  let d=Detector.shared
  d.frame(fingers:n,centroid:[0.5,0.5],time:1)
  d.frame(fingers:n,centroid:[0.5+x,0.5+y],time:1+dt)
  d.frame(fingers:0,centroid:.zero,time:1+dt)
 }
 var gate=ScrollGate()
 gate.contact(2,1);precondition(!gate.blocks(x:10,y:0,momentum:false,now:1))
 gate.contact(3,1);gate.horizontal=true
 precondition(gate.blocks(x:-10,y:1,momentum:false,now:1))
 gate.contact(0,1.1);precondition(gate.blocks(x:40,y:0,momentum:true,now:1.15))
 gate.contact(2,1.2);precondition(!gate.blocks(x:20,y:0,momentum:false,now:1.21))
 gate.contact(4,1.3);precondition(!gate.blocks(x:30,y:0,momentum:false,now:1.31))
 gesture(3,0,0);gesture(3,0.02,0.18);gesture(3,-0.3,0);gesture(3,0.3,0);gesture(4,0,0)
 gesture(4,0.4,0);gesture(4,0,0.4);gesture(2,0,0);gesture(5,0,0);gesture(4,0,0,0.03)
 p.running=false;gesture(4,0,0)
 let keys=[[21,1441792],[0,1048576],[8,1048576],[9,1048576],[36,0]]
 let expected=keys.flatMap{[$0+[1],$0+[0]]}
 precondition(Performer.events==expected)
 precondition(ShortcutHUD.shared.messages==["⌘A   全选","⌘C   复制","⌘V   粘贴"])
 print("HUD passed")
 let s=Slot(3,"down")
 await p.change(s,commands[3].1)
 precondition(p.binding(s) != nil)
 await p.change(s,nil)
 precondition(p.binding(s)==nil && p.maps.count==5)
 CFPreferencesSetAppValue("mappings" as CFString,nil,domain as CFString)
 CFPreferencesAppSynchronize(domain as CFString)
 print("PASS: 5 shortcuts, 6 exclusions, edit and reload")
 }
}
SWIFT
swiftc -D VERIFY -sdk "$sdk" -swift-version 5 -parse-as-library -module-cache-path "$TMPDIR/EasyTrackerModules" -target arm64-apple-macos15.0 Panel.swift Engine.swift ShortcutHUD.swift Model.swift Touch.swift ScrollGuard.swift "$tmp/"*.swift -o "$tmp/check"
"$tmp/check"
