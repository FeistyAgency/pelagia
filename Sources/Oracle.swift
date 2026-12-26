import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The harbourmaster: Apple's on-device model. It writes the log a few times a day and turns a sentence into a sea.
/// Runs locally in the system's own model service, so nothing is downloaded and nothing leaves the Mac.
enum Oracle {
    enum Status { case ready,off(String) }
    static var status: Status {
        #if canImport(FoundationModels)
        if #available(macOS 26.0,*) { switch SystemLanguageModel.default.availability { case .available: return .ready
            case .unavailable(.appleIntelligenceNotEnabled): return .off("Turn on Apple Intelligence for written forecasts")
            case .unavailable(.modelNotReady): return .off("Apple's model is still downloading")
            default: return .off("Not supported on this Mac") } }
        #endif
        return .off("Needs macOS 26")
    }
    static func log(_ r: Report) async->String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0,*),case .ready=status { let s=LanguageModelSession(instructions:"You are a veteran harbourmaster writing one entry in the day's log. Two short sentences, under 32 words total. Concrete, dry, observant, a little poetic. Use only the facts given. No greetings, no lists, no quotation marks.")
            return try? await s.respond(to:r.facts,options:GenerationOptions(temperature:0.8)).content.trimmingCharacters(in:.whitespacesAndNewlines) }
        #endif
        return nil
    }
    struct Wish { var sea=SeaState(),view: String?,hour: Double? }
    /// "a cold dawn after a storm, long lines rolling in" → a sea, a view and a time of day
    static func imagine(_ text: String,base: SeaState,facing: Double) async->Wish {
        #if canImport(FoundationModels)
        if #available(macOS 26.0,*),case .ready=status { let s=LanguageModelSession(instructions:"Translate a description of the sea into physical settings. Be faithful and vivid. Calm: wind 0-3 m/s. Fresh trade winds: 9. Gale: 20. Hurricane: 35.")
            if let g=try? await s.respond(to:text,generating:SeaWish.self).content { var o=Wish(); var st=base; st.wind=clampd(g.windSpeed,0,38); st.windDir=Astro.rev(facing+(g.windBlowsOffshore ? 165:15)); st.seaHs=clampd(0.019*st.wind*st.wind*(g.windBlowsOffshore ? 0.3:0.8),0.03,12); st.seaTp=max(1.3,3.95*sqrt(st.seaHs)); st.swells[0]=Swell(hs:clampd(g.swellHeight,0.1,12),tp:clampd(g.swellPeriod,6,21),dir:Astro.rev(facing+6),spread:55); st.swells[1]=Swell(hs:st.swells[0].hs*0.25,tp:9,dir:Astro.rev(facing-26),spread:28); st.swells[2]=Swell(hs:st.swells[0].hs*0.15,tp:18,dir:Astro.rev(facing+14),spread:80)
                Self.sky(&st,cloud:clampd(g.cloudCover,0,1),rain:clampd(g.rain,0,1),fog:clampd(g.fog,0,1),storm:g.lightning); o.sea=st; o.hour=clampd(g.hourOfDay,0,23.9); o.view=Vantage.all.first{$0.id==g.view.rawValue}?.id; return o } }
        #endif
        return keywords(text,base:base,facing:facing)
    }
    static func sky(_ s: inout SeaState,cloud: Double,rain: Double,fog: Double,storm: Bool) { s.cloud=max(cloud*0.98,rain*0.85); s.rain=rain; s.fog=fog; s.lightning=storm ? 0.8:0; s.top=2.2+s.cloud*1.4+rain*3; s.base=1.2-0.6*rain; s.density=24+22*rain; s.cirrus=cloud<0.6 ? 0.5:0.3; s.haze=0.8+1.4*max(rain,fog); s.pressure=1021-s.wind*1.6-rain*14 }
    /// plain word matching, for Macs without the model
    static func keywords(_ text: String,base: SeaState,facing: Double)->Wish {
        let t=text.lowercased(); func has(_ w: String...)->Bool { w.contains{t.contains($0)} }; var o=Wish(); var m=Mood.dawn
        if has("hurricane","typhoon","cyclone","apocal") { m = .hurricane } else if has("after the storm","after a storm","clearing") { m = .clearing } else if has("lightning","thunder","squall") { m = .squall } else if has("storm","gale","violent","rough","angry") { m = .storm } else if has("mist","fog","haze") { m = .mist } else if has("glass","calm","still","flat","mirror","peace") { m = .glass } else if has("trade","breez","windy","chop") { m = .trade } else if has("big","huge","groundswell","lines","heavy","monster","sets") { m = .ground }
        o.sea=m.state(base,facing:facing); if has("clear","cloudless","blue sky") { o.sea.cloud=0.06; o.sea.cirrus=0.15; o.sea.rain=0 }; if has("overcast","grey","gray","gloom") { o.sea.cloud=0.88; o.sea.top=2.6 }; if has("rain") { o.sea.rain=max(o.sea.rain,0.6); o.sea.cloud=max(o.sea.cloud,0.85) }
        if has("sunset","dusk","golden","evening") { o.hour=17.9 } else if has("dawn","sunrise","first light","morning") { o.hour=6.1 } else if has("midnight","night","moon","stars") { o.hour=22.5 } else if has("noon","midday","tropical") { o.hour=11.5 }
        if has("underwater","beneath","under the","below","diving") { o.view="below" } else if has("drone","aerial","above","overhead") { o.view="drone" } else if has("beach","shore","sand") { o.view="shore" } else if has("cliff","headland") { o.view="cliff" } else if has("ship","boat","bridge","deck") { o.view="bridge" } else if has("orbit","space","planet","earth") { o.view="orbit" } else if has("swim","floating","in the water") { o.view="line" } else if has("horizon","open ocean","middle of") { o.view="open" }
        return o
    }
}
#if canImport(FoundationModels)
@available(macOS 26.0,*) @Generable struct SeaWish {
    @Generable enum View: String { case cliff,shore,drone,open,road,bridge,line,below,orbit }
    @Guide(description:"wind speed in metres per second, 0 to 38") var windSpeed: Double
    @Guide(description:"true when the wind blows from land to sea, grooming the waves") var windBlowsOffshore: Bool
    @Guide(description:"swell height in metres, 0.1 to 12") var swellHeight: Double
    @Guide(description:"swell period in seconds, 6 to 21") var swellPeriod: Double
    @Guide(description:"0 clear to 1 overcast") var cloudCover: Double
    @Guide(description:"0 dry to 1 torrential") var rain: Double
    @Guide(description:"0 clear air to 1 dense fog") var fog: Double
    var lightning: Bool
    @Guide(description:"local hour, 0 to 24. Sunrise is 6, sunset is 18") var hourOfDay: Double
    @Guide(description:"cliff: high headland. shore: on the sand. drone: straight down. open: mid-ocean. road: long lens at sun or moon. bridge: ship in weather. line: swimmer's eye. below: underwater. orbit: from space") var view: View
}
#endif
