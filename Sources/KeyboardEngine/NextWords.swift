import Foundation

/// What usually comes next: the three words the bar offers after a space,
/// before anything is typed. A small hand-written table of the commonest
/// continuations, per language; nothing is learned from what people write,
/// so nothing they write is stored.
public enum NextWords {
    public enum Language { case english, spanish }

    /// Words to offer after `context` (the text before the cursor, ending in
    /// a space or empty). Empty when the last word says nothing.
    public static func predictions(after context: String, language: Language) -> [String] {
        let table = language == .english ? english : spanish
        guard let previous = SentenceLanguage.sentenceWords(before: context + " ").last else { return table[start] ?? [] }
        return table[previous.lowercased().replacingOccurrences(of: "’", with: "'")] ?? []
    }

    private static let start = "<start>"
    private static let english = parse(englishTable)
    private static let spanish = parse(spanishTable)

    private static func parse(_ text: String) -> [String: [String]] {
        var table: [String: [String]] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            table[parts[0].trimmingCharacters(in: .whitespaces)] = parts[1].split(separator: " ").map(String.init)
        }
        return table
    }

    private static let englishTable = """
    <start>: I The I'm
    i: am have don't
    i'm: not going so
    i'll: be have let
    i've: been got never
    you: are can have
    he: is was has
    she: is was has
    it: is was will
    it's: a not been
    we: are have can
    they: are have were
    the: best same first
    a: lot few little
    an: email example hour
    to: be the get
    of: the a my
    in: the a my
    on: the my a
    at: the home least
    for: the a you
    with: you the a
    and: the I then
    but: I it the
    or: not a the
    so: I much we
    if: you I it
    is: a the not
    are: you we not
    was: a the not
    were: you not the
    be: a able the
    been: a able working
    have: a to you
    has: been a to
    had: a to been
    do: you not it
    does: it not anyone
    did: you not it
    don't: know have want
    can: you I be
    can't: wait believe do
    could: you be not
    would: be you like
    should: be I we
    will: be have not
    that: is was the
    this: is week one
    there: is are was
    here: is are you
    what: is are do
    when: you I are
    where: are is you
    who: is are was
    why: do is are
    how: are much do
    my: name friend phone
    your: email help time
    our: team meeting new
    their: own team new
    thank: you
    thanks: for so a
    please: let send be
    let: me us you
    let's: go do get
    see: you if the
    good: morning luck job
    happy: birthday to new
    hello: there everyone
    hi: there everyone
    hey: there what
    sorry: for I about
    not: sure a the
    no: problem worries one
    yes: I please it
    ok: thanks I so
    okay: thanks I so
    very: much good well
    too: much many late
    more: than information time
    looking: forward for at
    forward: to
    want: to you a
    need: to a you
    going: to on well
    just: a wanted got
    about: the it this
    from: the my you
    as: well soon a
    talk: to soon about
    call: me you
    know: if what that
    think: it I we
    hope: you this it
    love: you it this
    """

    private static let spanishTable = """
    <start>: Hola No Gracias
    hola: cómo buenos qué
    buenos: días
    buenas: tardes noches
    cómo: estás está va
    como: estás siempre te
    qué: tal pasa haces
    que: no se me
    de: la los nada
    la: verdad casa semana
    el: día lunes problema
    los: dos días
    las: dos cosas
    un: poco abrazo momento
    una: vez cosa semana
    en: la el un
    a: la las ver
    al: final menos
    por: favor qué eso
    para: que el la
    con: el la mucho
    sin: embargo problema
    y: yo no el
    pero: no ya es
    no: sé hay te
    sí: claro pero
    si: quieres no puedes
    me: parece gusta avisas
    te: quiero aviso parece
    se: puede me
    lo: que siento mismo
    nos: vemos
    es: que un muy
    está: bien en muy
    estoy: en bien de
    están: en bien
    estamos: en bien
    estás: bien en
    son: las los
    soy: yo de
    muchas: gracias
    gracias: por a
    muy: bien buen
    más: de o tarde
    todo: bien el
    todos: los
    ya: no está te
    yo: no también te
    hay: que un una
    tengo: que un una
    tienes: que razón
    tiene: que
    quiero: que ir
    puedo: ir hacer
    puedes: venir
    voy: a para
    vamos: a
    va: a
    hasta: luego mañana pronto
    feliz: cumpleaños día
    buen: día
    cuando: quieras puedas
    mañana: te en a
    hoy: no en es
    ahora: sí no mismo
    porque: no es
    también: te me
    vale: gracias
    ok: gracias
    listo: gracias
    claro: que
    """
}
