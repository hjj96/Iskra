import IskraCore
import Foundation
let proposed: [(WeaponID,WeaponID)] = [(.arc,.beltgun),(.cannon,.trigon),(.grenadeLauncher,.deflector)]
var distinct = Set<Set<WeaponID>>()
var deployments = 0
var c = [Int:Int](), cp = [Int:Int]()
func add(_ chosen: Set<WeaponID>, _ pos: Int) {
    if pos == MountSlot.allCases.count {
        deployments += 1
        if distinct.insert(chosen).inserted {
           let n = WeaponLink.allCases.filter { chosen.isSuperset(of:$0.weapons) }.count
           c[n,default:0]+=1
           let extra = proposed.filter {chosen.contains($0.0) && chosen.contains($0.1)}.count
           cp[n+extra,default:0]+=1
        }
        return
    }
    let slot = MountSlot.allCases[pos]
    for w in WeaponID.allCases where !chosen.contains(w) && w.definition.mounts.contains(slot) {
       add(chosen.union([w]),pos+1)
    }
}
add([],0)
print("weapons",distinct.count,deployments,c,cp)
var h = [Int:Int](), hp=[Int:Int](), names=Set<String>()
let alt: [(ChassisPart,ChassisBranchID,ChassisPart,ChassisBranchID)] = [(.legs,.e,.core,.e),(.legs,.c,.back,.g),(.arms,.e,.core,.b),(.head,.e,.back,.j),(.legs,.f,.back,.c),(.legs,.f,.arms,.b)]
func chassis(_ mods:[ChassisModule]) {
    if mods.count==5 {
        let build=ChassisBuild(modules:mods)!
        let families=build.eligibleFamilies(includeArchived:true)
        h[families.count,default:0]+=1
        names.formUnion(families.map{$0.displayName})
        let extra=alt.filter {build.hasBranch($0.0,$0.1) && build.hasBranch($0.2,$0.3)}.count
        hp[families.count+extra,default:0]+=1
        return
    }
    let part=ChassisPart.allCases[mods.count]
    for b in part.chassisDefinition.campaignBranches {
        chassis(mods+[ChassisModule(part:part,rank:3,branch:b.id)!])
    }
}
chassis([])
print("branches",h,hp,names)
