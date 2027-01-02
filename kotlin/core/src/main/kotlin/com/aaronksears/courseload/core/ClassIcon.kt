package com.aaronksears.courseload.core

import java.text.Normalizer

/** The pictures a class can have. The server keeps the short name. The same list and guesses as ios/Core/ClassIcon.swift. */
class ClassIcon private constructor(val id: String, /** In the symbol font. */ val symbol: String, val name: String, words: String) {
    /** Beginnings of words that suggest it. One ending in a period has to be the whole word. */
    val words = words.split(" ").filter { it.isNotEmpty() }

    companion object {
        private fun i(id: String, symbol: String, name: String, words: String) = ClassIcon(id, symbol, name, words)
        val groups = listOf(
            "Science" to listOf(
                i("flask", "science", "Flask", "chem orgo ochem"), i("atom", "orbit", "Atom", "physics phys. phscs. quantum nuclear"), i("microbe", "microbiology", "Microbe", "microbio mmbio virol immun"),
                i("leaf", "eco", "Leaf", "bio biol ecolog botan plant environ sustain"), i("paw", "pets", "Paw print", "zoo animal veterin"), i("brain", "psychology", "Brain", "psych neuro cognit"),
                i("stethoscope", "stethoscope", "Stethoscope", "nurs medic anatom physiol clinic health"), i("pills", "pill", "Pills", "pharm"), i("fossil", "genetics", "Fossil", "geolog paleo evolution"),
                i("mountain", "landscape", "Mountain", "earth outdoor"), i("weather", "partly_cloudy_day", "Weather", "meteor climat weather atmosph"), i("stars", "nightlight", "Night sky", "astro space cosmo")),
            "Math and technology" to listOf(
                i("function", "function", "Function", "math calc algebra precalc differential"), i("sum", "functions", "Sum", "discrete analysis number"), i("angle", "square_foot", "Angle", "geometr trig"),
                i("chart", "bar_chart", "Bar chart", "stat. stats. statist data probab"), i("laptop", "laptop_mac", "Laptop", "comput informat cyber"), i("code", "code", "Code", "program software cs. web coding develop"),
                i("chip", "memory", "Chip", "electric circuit ece. digital"), i("network", "hub", "Network", "network systems"), i("gears", "settings_suggest", "Gears", "engineer mechan robot"),
                i("tools", "construction", "Tools", "shop manufactur construct"), i("drafting", "design_services", "Pencil and ruler", "design architect draft"), i("cube", "deployed_code", "Cube", "material model")),
            "People and society" to listOf(
                i("columns", "account_balance", "Columns", "histor civiliz politic govern classic poli. hist."), i("scroll", "history_edu", "Scroll", "ancient constitution heritage"), i("globe", "public", "Globe", "geograph world global internat"),
                i("scales", "balance", "Scales", "law. legal justice ethic crimin"), i("people", "groups", "People", "sociol anthrop social family"), i("teaching", "school", "Graduation cap", "educat teach seminar college student"),
                i("briefcase", "work", "Briefcase", "business manage career leader entrepren"), i("money", "payments", "Money", "financ account tax"), i("trend", "trending_up", "Trend line", "econ macro micro invest market"),
                i("megaphone", "campaign", "Megaphone", "advertis public relations"), i("idea", "lightbulb", "Light bulb", "philos logic innovat think"), i("hands", "volunteer_activism", "Hands", "relig theolog bible scriptur book-of-mormon rel.")),
            "Language and arts" to listOf(
                i("pencil", "edit", "Pencil", "writ wrtg. composition essay"), i("book", "menu_book", "Open book", "english literat reading engl."), i("books", "library_books", "Books", "library research humanit"),
                i("letters", "translate", "Dictionary", "spanish french german latin greek chinese japanese korean russian arabic italian portuguese linguist language"), i("talk", "forum", "Speech bubbles", "speech communic comms. debate"), i("masks", "theater_comedy", "Theater masks", "theat drama acting"),
                i("palette", "palette", "Paint palette", "art. arts. paint draw ceramic"), i("camera", "photo_camera", "Camera", "photo"), i("film", "movie", "Film", "film media cinema tma."),
                i("music", "music_note", "Music note", "music choir song band orchestr"), i("piano", "piano", "Piano", "piano"), i("guitar", "music_video", "Guitar", "guitar")),
            "Everything else" to listOf(
                i("run", "directions_run", "Runner", "exercise fitness running kinesi pe. wellness"), i("weights", "fitness_center", "Dumbbell", "weight strength"), i("ball", "sports_basketball", "Basketball", "basketball sport"),
                i("food", "restaurant", "Fork and knife", "nutrit food culin cook diet"), i("plane", "flight", "Airplane", "aviat aero flight travel"), i("water", "water_drop", "Water drop", "water ocean marine swim"),
                i("tree", "park", "Tree", "forest landscap"), i("heart", "favorite", "Heart", "relationship marriage"), i("puzzle", "extension", "Puzzle piece", "special elective"),
                i("star", "star", "Star", ""), i("flag", "flag", "Flag", "american rotc militar"), i("closed", "book", "Textbook", "")),
        )
        val all = groups.flatMap { it.second }

        /** The one chosen for a class, or else the best guess from its name, code and nicknames. */
        fun of(k: Klass) = all.firstOrNull { it.id == k.icon } ?: guess(k.name, k.classNumber, k.nicknames)

        fun guess(name: String, code: String? = null, nicknames: String? = null): ClassIcon {
            // The longest match wins, so "microbiology" isn't economics' "micro". The name counts before the code.
            for (part in listOf(name, code, nicknames)) {
                val said = Normalizer.normalize(part.orEmpty().lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}"), "").split(Regex("[^\\p{L}]+")).filter { it.isNotEmpty() }
                var best: ClassIcon? = null; var size = 0
                for (icon in all) for (w in icon.words) {
                    val stem = w.removeSuffix(".")
                    if (stem.length > size && said.any { if (w.endsWith(".")) it == stem else it.startsWith(stem) }) { best = icon; size = stem.length }
                }
                if (best != null) return best
            }
            return all.last()
        }
    }
}
