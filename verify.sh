#!/bin/bash
set -eu
sdk="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk}"
if [ ! -d "$sdk" ]; then sdk="$(xcrun --sdk macosx --show-sdk-path)"; fi
cd "$(dirname "$0")"
mkdir -p build
tmp=$(mktemp -d "$PWD/build/tests.XXXXXX")
[[ $(plutil -extract CFBundleIdentifier raw Info.plist) == local.lester.EasyTracker.isolated ]]
[[ $(plutil -extract CFBundleShortVersionString raw Info.plist) == 2.1.0 ]]
[[ $(plutil -extract CFBundleVersion raw Info.plist) == 7 ]]
cat > "$tmp/Test.swift" <<'SWIFT'
import SwiftUI
@main struct Check {
 @MainActor static func main() async throws {
 let p=Panel.shared
 let sample=try Data(contentsOf:URL(fileURLWithPath:"InitialMappings.json"))
 if CommandLine.arguments.count == 2 {
   let saved = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
   let prefs = try PropertyListSerialization.propertyList(from:saved,format:nil) as! [String:Any]
   let data = prefs["mappings"] as! Data
   let before = try JSONDecoder().decode([Mapping].self,from:data)
   let defaults = try JSONDecoder().decode([Mapping].self,from:sample)
   precondition(before.count == 6 && Set(before.map(\.id)).count == 6)
   precondition(prefs["locks"] == nil && prefs["minTapDuration"] as? Double == 0.08)
   savePref("mappings",data)
   savePref("minTapDuration",prefs["minTapDuration"])
   p.reload()
   for m in defaults {
     precondition(p.maps.contains { $0.enabled && $0.trigger == m.trigger && $0.action == m.action })
   }
   Multitouch.available=true
   ScrollGuard.shared.simulatedTap=true
   p.checkService(allowed:false,now:0)
   precondition(!p.running && p.deviceTitle == "等待辅助功能授权")
   for t in [1,16,31] {
     p.checkService(allowed:true,now:Double(t))
     precondition(p.running && p.filterReady && p.maps == before && p.minimum == 0.08 && p.locks.isEmpty)
     if t < 31 { try await Task.sleep(for:.seconds(15)) }
   }
   precondition(readPref(domain,"mappings") as? Data == data)
   print("PASS: saved mappings, UUIDs, threshold, locks, simulated authorization and idle")
   return
 }
 savePref("mappings", sample)
 p.reload()
 precondition(p.maps.count==6)
 p.system=["4-up":"调度中心"]
 p.running=true
 func gesture(_ n:Int,_ x:Float,_ y:Float,_ dt:Double=0.18) {
  let d=Detector.device(1)
  d.receive(n,[0.5,0.5],1,age:0,id:1)
  d.receive(n,[0.5+x,0.5+y],1+dt,age:0,id:1)
  d.receive(0,.zero,1+dt,age:0,id:1)
 }
 var gate=ScrollGate()
 gate.contact(2,1);precondition(!gate.blocks(x:10,y:0,momentum:false,now:1))
 gate.contact(3,1);gate.directions=["left","up"]
 precondition(gate.blocks(x:-10,y:1,momentum:false,now:1))
 gate.contact(0,1.1);precondition(gate.blocks(x:-40,y:0,momentum:true,now:1.15))
 gate.contact(2,1.2);precondition(!gate.blocks(x:20,y:0,momentum:false,now:1.21))
 gate.contact(4,1.3);precondition(!gate.blocks(x:30,y:0,momentum:false,now:1.31))
 gesture(3,0,0);gesture(3,0.02,0.18);gesture(3,-0.3,0);gesture(3,0.3,0);gesture(4,0,0);gesture(5,0,0)
 gesture(4,0.4,0);gesture(4,0,0.4);gesture(2,0,0);gesture(6,0,0);gesture(4,0,0,0.03)
 p.running=false;gesture(4,0,0)
 let keys=[[21,1441792],[0,1048576],[8,1048576],[9,1048576],[36,0],[7,1048576]]
 let expected=keys.flatMap{[$0+[1],$0+[0]]}
 precondition(Performer.events==expected)
 precondition(ShortcutHUD.shared.messages==["⌘A   全选","⌘C   复制","⌘V   粘贴"])
 print("HUD passed")
 p.running=true
 func frame(_ id:UInt,_ n:Int,_ t:Double,_ age:Double=0) {
   Detector.device(id).receive(n,[0.5,0.5],t,age:age,id:id)
 }
 for n in [3,4] {
   frame(1,n,0);frame(1,n,0.1);frame(1,n+1,0.11);frame(1,n,0.12);frame(1,0,0.2)
 }
 frame(1,3,0);frame(1,3,0.1);frame(1,0,0.2,0.3)
 for f in [Focus(pid:2,window:1),Focus(pid:1,window:2)] {
   frame(1,3,0);frame(1,3,0.1);Focus.simulated=f;frame(1,0,0.2)
   Focus.simulated=Focus(pid:1,window:1)
 }
 frame(1,4,0);frame(1,4,0.1);Detector.cancelAll();frame(1,0,0.2)
 precondition(Performer.events == expected)
 print("PASS: extra fingers, stale queue, PID/window change, activation cancel")
 Performer.events=[]
 frame(1,3,0);frame(2,4,0);frame(1,3,0.1);frame(2,4,0.1);frame(2,0,0.15);frame(1,0,0.2)
 precondition(Performer.events == [keys[4],keys[0]].flatMap{[$0+[1],$0+[0]]})
 Performer.events=[]
 p.maps.append(Mapping(trigger:Trigger(fingers:3,motion:.hold),action:.key(.returnKey)))
 frame(1,3,0);frame(1,3,0.3);Detector.cancelAll();Detector.disconnect()
 precondition(Performer.events == [[36,0,1],[36,0,0]])
 p.maps.removeLast()
 print("PASS: two devices and exactly one key up on cancelled hold")
 Performer.events=[]
 p.maps.append(Mapping(trigger:Trigger(fingers:3,motion:.hold),action:.key(.returnKey)))
 frame(1,3,0);frame(1,3,0.3);frame(1,4,0.32)
 precondition(Performer.events == [[36,0,1],[36,0,0]])
 frame(1,0,0.4)
 frame(1,3,1);frame(1,3,1.3)
 Focus.simulated=Focus(pid:1,window:2)
 try await Task.sleep(for:.milliseconds(450))
 precondition(Performer.events == [[36,0,1],[36,0,0],[36,0,1],[36,0,0]])
 Detector.disconnect();p.maps.removeLast()
 print("PASS: hold finger change and window switch release")
 Performer.events=[]
 Performer.fail=true; gesture(4,0,0); Performer.fail=false
 precondition(p.status.hasPrefix("未投递") && Performer.events.isEmpty)
 let old=p.maps[0].action
 p.maps[0].action = .open("ignored");gesture(3,0,0)
 precondition(p.status=="不支持此动作" && Performer.events.isEmpty)
 p.maps[0].action=old
 for x in [Double.nan,Double.infinity,-1,0.61] { precondition(Panel.threshold(x)==0.08) }
 precondition(Panel.threshold(0.6)==0.6)
 gate=ScrollGate();gate.contact(3,1);gate.directions=["left","up"]
 precondition(!gate.blocks(x:12,y:1,momentum:false,now:1))
 precondition(gate.blocks(x:0,y:12,momentum:false,now:1))
 precondition(!gate.blocks(x:0,y:-12,momentum:false,now:1))
 print("PASS: failed post, unsupported action, thresholds and directional scroll")
 p.running=false
 savePref("mappings", Data([0xff]))
 p.reload();p.reload()
 precondition(p.maps.isEmpty && p.base==nil && p.status==Panel.invalid)
 savePref("mappings", sample)
 p.reload()
 precondition(p.maps.count==6 && p.status.isEmpty)
 print("PASS: corrupt configuration, persistent error and recovery")
 let s=Slot(3,"down")
 await p.change(s,commands[3].1)
 precondition(p.binding(s) != nil)
 await p.change(s,nil)
 precondition(p.binding(s)==nil && p.maps.count==6)
 let filter = ScrollGuard.shared
 filter.simulatedTap = true
 func tick(_ t: Double, _ allowed: Bool = true) { p.checkService(allowed: allowed, now: t) }
 tick(0,false)
 precondition(p.deviceTitle == "等待辅助功能授权" && Multitouch.attempts == 0)
 tick(0); tick(1)
 precondition(p.deviceTitle == "触控板未连接")
 Multitouch.emptyList = false
 tick(2)
 precondition(p.deviceTitle == "触控板服务未就绪")
 print("PASS: awaiting permission, empty list, device service failure")
 precondition(!p.running && Multitouch.attempts == 1)
 Multitouch.available = true
 tick(5)
 precondition(p.running && p.filterReady && filter.attempts == 1)
 var updates = 0
 let observer = p.objectWillChange.sink { updates += 1 }
 gesture(2,0,0);precondition(updates==0)
 for _ in 0..<10000 { filter.notify(.tapDisabledByTimeout); filter.notify(.tapDisabledByUserInput) }
 precondition(updates == 0 && filter.attempts == 1)
 tick(10); tick(11)
 precondition(!p.filterReady && filter.attempts == 1)
 tick(15); filter.notify(.tapDisabledByTimeout); tick(20); tick(25)
 precondition(filter.attempts == 2 && !p.filterReady)
 tick(30)
 precondition(filter.attempts == 3 && p.filterReady)
 updates = 0
 for t in 31...120 { tick(Double(t)) }
 precondition(updates == 0 && filter.attempts == 3)
 withExtendedLifetime(observer) {}
 Multitouch.available = false
 tick(121)
 precondition(!p.running && !p.filterReady)
 Multitouch.available = true
 tick(126)
 precondition(p.running && p.filterReady)
 p.suspend(); p.suspend()
 let attempts = Multitouch.attempts
 tick(200); precondition(!p.running && Multitouch.attempts == attempts)
 p.wake(); tick(201); p.wake(); tick(202)
 precondition(p.running && Multitouch.attempts == attempts + 1)
 tick(203,false); precondition(!p.running && !p.filterReady && p.deviceTitle == "等待辅助功能授权")
 p.paused = true; tick(204); precondition(!p.running && p.deviceTitle == "手势已暂停")
 p.paused = false; filter.simulatedTap = false
 let previous = filter.attempts
 for i in 0...600 { tick(205 + Double(i)) }
 precondition(filter.attempts - previous == 13 && !p.filterReady)
 filter.simulatedTap = true; tick(900); precondition(p.filterReady)
 p.filterEnabled=false; tick(901)
 precondition(p.running && !p.filterReady)
 p.filterEnabled=true; tick(902)
 precondition(p.running && p.filterReady)
 print("PASS: filter toggle, two-finger updates=0, stable service updates=0")
 print("PASS: disconnect, 20000 disable events, idle, sleep, wake, permissions, pause, backoff")
 savePref("mappings", nil)
 print("PASS: 6 shortcuts, 6 exclusions, edit and reload")
 }
}
SWIFT
swiftc -D VERIFY -sdk "$sdk" -swift-version 5 -parse-as-library -module-cache-path "$PWD/build/modules" -target arm64-apple-macos15.0 Panel.swift Engine.swift ShortcutHUD.swift Model.swift Touch.swift ScrollGuard.swift "$tmp/"*.swift -o "$tmp/check"
"$tmp/check" "$@"
