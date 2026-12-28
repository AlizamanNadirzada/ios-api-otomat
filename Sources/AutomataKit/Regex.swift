public enum RegexError: Error, Equatable {
    case unknownSymbol(String)
    case unexpected(String)
}

/// Sembolleri kelime olan düzgün ifadeler: `(login (request | retry)* logout)*`
/// İşleçler: boşluk (art arda ekleme), | * + ? ve parantez.
public indirect enum RegexNode: Equatable, Sendable {
    case empty
    case symbol(String)
    case concat(RegexNode, RegexNode)
    case union(RegexNode, RegexNode)
    case star(RegexNode)

    public static func parse(_ text: String) throws -> RegexNode {
        var parser = Parser(text)
        let node = try parser.union()
        if let extra = parser.peek { throw RegexError.unexpected(extra) }
        return node
    }

    private struct Parser {
        var tokens: [String] = []
        var position = 0
        var peek: String? { position < tokens.count ? tokens[position] : nil }

        init(_ text: String) {
            var word = ""
            for c in text {
                if c.isLetter || c.isNumber || c == "_" { word.append(c); continue }
                if !word.isEmpty { tokens.append(word); word = "" }
                if !c.isWhitespace { tokens.append(String(c)) }
            }
            if !word.isEmpty { tokens.append(word) }
        }

        mutating func union() throws -> RegexNode {
            var node = try concat()
            while peek == "|" { position += 1; node = .union(node, try concat()) }
            return node
        }
        mutating func concat() throws -> RegexNode {
            var node: RegexNode?
            while let t = peek, t != "|", t != ")" {
                let next = try postfix()
                node = node.map { .concat($0, next) } ?? next
            }
            return node ?? .empty
        }
        mutating func postfix() throws -> RegexNode {
            var node = try atom()
            while let t = peek, ["*", "+", "?"].contains(t) {
                position += 1
                switch t {
                case "*": node = .star(node)
                case "+": node = .concat(node, .star(node))
                default: node = .union(node, .empty)
                }
            }
            return node
        }
        mutating func atom() throws -> RegexNode {
            guard let t = peek else { throw RegexError.unexpected("ifade sonu") }
            position += 1
            if t == "(" {
                let node = try union()
                guard peek == ")" else { throw RegexError.unexpected(peek ?? "ifade sonu") }
                position += 1
                return node
            }
            guard t.first!.isLetter else { throw RegexError.unexpected(t) }
            return .symbol(t)
        }
    }
}

extension NFA {
    /// Thompson kuruluşu.
    public init(_ regex: RegexNode, alphabet: [String]) throws {
        self.init(alphabet: alphabet)
        (start, accept) = try build(regex)
    }

    private mutating func build(_ node: RegexNode) throws -> (Int, Int) {
        switch node {
        case .empty:
            let s = newState(), e = newState()
            addLambda(s, e)
            return (s, e)
        case .symbol(let name):
            guard let a = alphabet.firstIndex(of: name) else { throw RegexError.unknownSymbol(name) }
            let s = newState(), e = newState()
            addMove(s, a, e)
            return (s, e)
        case .concat(let l, let r):
            let (s1, e1) = try build(l), (s2, e2) = try build(r)
            addLambda(e1, s2)
            return (s1, e2)
        case .union(let l, let r):
            let s = newState()
            let (s1, e1) = try build(l), (s2, e2) = try build(r)
            let e = newState()
            addLambda(s, s1); addLambda(s, s2); addLambda(e1, e); addLambda(e2, e)
            return (s, e)
        case .star(let inner):
            let s = newState()
            let (s1, e1) = try build(inner)
            let e = newState()
            addLambda(s, s1); addLambda(s, e); addLambda(e1, s1); addLambda(e1, e)
            return (s, e)
        }
    }
}
