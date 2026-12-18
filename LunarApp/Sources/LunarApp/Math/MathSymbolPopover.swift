import SwiftUI

/// Categories for mathematical symbol templates in the card editor popover.
public enum MathSymbolCategory: String, CaseIterable, Sendable, Identifiable {
    case all = "All"
    case operators = "Operators"
    case relations = "Relations"
    case arrows = "Arrows"
    case logic = "Logic"
    case sets = "Sets"
    case calculus = "Calculus"
    case matrices = "Matrices"
    case greek = "Greek"

    public var id: String { rawValue }

    public func label(in l10n: L10n) -> String {
        switch self {
        case .all: l10n.isItalian ? "Tutti" : "All"
        case .operators: l10n.isItalian ? "Operatori" : "Operators"
        case .relations: l10n.isItalian ? "Relazioni" : "Relations"
        case .arrows: l10n.isItalian ? "Frecce" : "Arrows"
        case .logic: l10n.isItalian ? "Logica" : "Logic"
        case .sets: l10n.isItalian ? "Insiemi" : "Sets"
        case .calculus: l10n.isItalian ? "Analisi" : "Calculus"
        case .matrices: l10n.isItalian ? "Matrici" : "Matrices"
        case .greek: l10n.isItalian ? "Greco" : "Greek"
        }
    }
}

/// A single insertable LaTeX symbol or matrix template.
public struct MathSymbolTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let nameIt: String
    public let latex: String
    public let preview: String
    public let category: MathSymbolCategory

    public init(name: String, nameIt: String? = nil, latex: String, preview: String, category: MathSymbolCategory) {
        self.id = "\(category.rawValue)-\(name)"
        self.name = name
        self.nameIt = nameIt ?? name
        self.latex = latex
        self.preview = preview
        self.category = category
    }

    public func localizedName(in l10n: L10n) -> String {
        l10n.isItalian ? nameIt : name
    }

    /// Formats markup for insertion into a card text field (`$...$` unless already wrapped or `\begin`).
    public var insertionText: String {
        if latex.hasPrefix("$") || latex.hasPrefix("\\begin") {
            return latex
        }
        return "$\(latex)$"
    }
}

/// Complete catalog of 176 atomic LaTeX symbol templates across 8 categories.
public enum MathSymbolCatalog {
    public static let all: [MathSymbolTemplate] = [
        // Operators (30)
        MathSymbolTemplate(name: "Fraction", nameIt: "Frazione", latex: "\\frac{a}{b}", preview: "a / b", category: .operators),
        MathSymbolTemplate(name: "Power", nameIt: "Potenza", latex: "x^{n}", preview: "xⁿ", category: .operators),
        MathSymbolTemplate(name: "Subscript", nameIt: "Pedice", latex: "x_{n}", preview: "xₙ", category: .operators),
        MathSymbolTemplate(name: "Square Root", nameIt: "Radice quadrata", latex: "\\sqrt{x}", preview: "√x", category: .operators),
        MathSymbolTemplate(name: "Nth Root", nameIt: "Radice n-esima", latex: "\\sqrt[n]{x}", preview: "ⁿ√x", category: .operators),
        MathSymbolTemplate(name: "Plus-Minus", nameIt: "Più o meno", latex: "\\pm", preview: "±", category: .operators),
        MathSymbolTemplate(name: "Minus-Plus", nameIt: "Meno o più", latex: "\\mp", preview: "∓", category: .operators),
        MathSymbolTemplate(name: "Times", nameIt: "Per", latex: "\\times", preview: "×", category: .operators),
        MathSymbolTemplate(name: "Divide", nameIt: "Diviso", latex: "\\div", preview: "÷", category: .operators),
        MathSymbolTemplate(name: "Dot", nameIt: "Punto", latex: "\\cdot", preview: "·", category: .operators),
        MathSymbolTemplate(name: "Compose", nameIt: "Composizione", latex: "\\circ", preview: "∘", category: .operators),
        MathSymbolTemplate(name: "Star", nameIt: "Asterisco", latex: "\\ast", preview: "∗", category: .operators),
        MathSymbolTemplate(name: "Direct Sum", nameIt: "Somma diretta", latex: "\\oplus", preview: "⊕", category: .operators),
        MathSymbolTemplate(name: "Tensor Product", nameIt: "Prod. tensoriale", latex: "\\otimes", preview: "⊗", category: .operators),
        MathSymbolTemplate(name: "Binomial", nameIt: "Binomiale", latex: "\\binom{n}{k}", preview: "C(n, k)", category: .operators),
        MathSymbolTemplate(name: "Absolute Value", nameIt: "Valore assoluto", latex: "|x|", preview: "|x|", category: .operators),
        MathSymbolTemplate(name: "Norm", nameIt: "Norma", latex: "\\|x\\|", preview: "‖x‖", category: .operators),
        MathSymbolTemplate(name: "Floor", nameIt: "Parte int. inf.", latex: "\\lfloor x \\rfloor", preview: "⌊x⌋", category: .operators),
        MathSymbolTemplate(name: "Ceiling", nameIt: "Parte int. sup.", latex: "\\lceil x \\rceil", preview: "⌈x⌉", category: .operators),
        MathSymbolTemplate(name: "Inner Product", nameIt: "Prodotto scalare", latex: "\\langle u, v \\rangle", preview: "⟨u, v⟩", category: .operators),
        MathSymbolTemplate(name: "Infinity", nameIt: "Infinito", latex: "\\infty", preview: "∞", category: .operators),
        MathSymbolTemplate(name: "Degree", nameIt: "Grado", latex: "^{\\circ}", preview: "°", category: .operators),
        MathSymbolTemplate(name: "Ellipsis", nameIt: "Puntini", latex: "\\dots", preview: "…", category: .operators),
        MathSymbolTemplate(name: "Centered Dots", nameIt: "Puntini centrati", latex: "\\cdots", preview: "⋯", category: .operators),
        MathSymbolTemplate(name: "Vector", nameIt: "Vettore", latex: "\\vec{v}", preview: "v⃗", category: .operators),
        MathSymbolTemplate(name: "Hat", nameIt: "Cappello", latex: "\\hat{x}", preview: "x̂", category: .operators),
        MathSymbolTemplate(name: "Bar", nameIt: "Barra", latex: "\\bar{x}", preview: "x̄", category: .operators),
        MathSymbolTemplate(name: "Tilde", nameIt: "Tilde", latex: "\\tilde{x}", preview: "x̃", category: .operators),
        MathSymbolTemplate(name: "Overline", nameIt: "Sopralinea", latex: "\\overline{z}", preview: "z̄", category: .operators),
        MathSymbolTemplate(name: "Modulo", nameIt: "Modulo", latex: "\\pmod{n}", preview: "(mod n)", category: .operators),

        // Relations (23)
        MathSymbolTemplate(name: "Less Than", nameIt: "Minore", latex: "<", preview: "<", category: .relations),
        MathSymbolTemplate(name: "Greater Than", nameIt: "Maggiore", latex: ">", preview: ">", category: .relations),
        MathSymbolTemplate(name: "Less or Equal", nameIt: "Minore o uguale", latex: "\\le", preview: "≤", category: .relations),
        MathSymbolTemplate(name: "Greater or Equal", nameIt: "Maggiore o uguale", latex: "\\ge", preview: "≥", category: .relations),
        MathSymbolTemplate(name: "Not Equal", nameIt: "Diverso", latex: "\\neq", preview: "≠", category: .relations),
        MathSymbolTemplate(name: "Much Less", nameIt: "Molto minore", latex: "\\ll", preview: "≪", category: .relations),
        MathSymbolTemplate(name: "Much Greater", nameIt: "Molto maggiore", latex: "\\gg", preview: "≫", category: .relations),
        MathSymbolTemplate(name: "Approx", nameIt: "Approssimato", latex: "\\approx", preview: "≈", category: .relations),
        MathSymbolTemplate(name: "Equivalent", nameIt: "Equivalente", latex: "\\equiv", preview: "≡", category: .relations),
        MathSymbolTemplate(name: "Not Equivalent", nameIt: "Non equivalente", latex: "\\not\\equiv", preview: "≢", category: .relations),
        MathSymbolTemplate(name: "Similar", nameIt: "Simile", latex: "\\sim", preview: "∼", category: .relations),
        MathSymbolTemplate(name: "Asymptotic", nameIt: "Asintotico", latex: "\\simeq", preview: "≃", category: .relations),
        MathSymbolTemplate(name: "Congruent", nameIt: "Congruente", latex: "\\cong", preview: "≅", category: .relations),
        MathSymbolTemplate(name: "Proportional", nameIt: "Proporzionale", latex: "\\propto", preview: "∝", category: .relations),
        MathSymbolTemplate(name: "Defined As", nameIt: "Definito come", latex: "\\coloneqq", preview: "≔", category: .relations),
        MathSymbolTemplate(name: "Perpendicular", nameIt: "Perpendicolare", latex: "\\perp", preview: "⊥", category: .relations),
        MathSymbolTemplate(name: "Parallel", nameIt: "Parallelo", latex: "\\parallel", preview: "∥", category: .relations),
        MathSymbolTemplate(name: "Divides", nameIt: "Divide", latex: "\\mid", preview: "∣", category: .relations),
        MathSymbolTemplate(name: "Does Not Divide", nameIt: "Non divide", latex: "\\nmid", preview: "∤", category: .relations),
        MathSymbolTemplate(name: "Normal Subgroup", nameIt: "Sottogruppo norm.", latex: "\\triangleleft", preview: "◁", category: .relations),
        MathSymbolTemplate(name: "Angle", nameIt: "Angolo", latex: "\\angle", preview: "∠", category: .relations),
        MathSymbolTemplate(name: "Precedes", nameIt: "Precede", latex: "\\prec", preview: "≺", category: .relations),
        MathSymbolTemplate(name: "Succeeds", nameIt: "Segue", latex: "\\succ", preview: "≻", category: .relations),

        // Arrows (13)
        MathSymbolTemplate(name: "Right Arrow", nameIt: "Freccia destra", latex: "\\to", preview: "→", category: .arrows),
        MathSymbolTemplate(name: "Left Arrow", nameIt: "Freccia sinistra", latex: "\\leftarrow", preview: "←", category: .arrows),
        MathSymbolTemplate(name: "Left-Right Arrow", nameIt: "Freccia doppia", latex: "\\leftrightarrow", preview: "↔", category: .arrows),
        MathSymbolTemplate(name: "Maps To", nameIt: "Mappa in", latex: "\\mapsto", preview: "↦", category: .arrows),
        MathSymbolTemplate(name: "Implies", nameIt: "Implica", latex: "\\implies", preview: "⟹", category: .arrows),
        MathSymbolTemplate(name: "Implied By", nameIt: "Implicato da", latex: "\\impliedby", preview: "⟸", category: .arrows),
        MathSymbolTemplate(name: "If and Only If", nameIt: "Se e solo se", latex: "\\iff", preview: "⟺", category: .arrows),
        MathSymbolTemplate(name: "Up Arrow", nameIt: "Freccia su", latex: "\\uparrow", preview: "↑", category: .arrows),
        MathSymbolTemplate(name: "Down Arrow", nameIt: "Freccia giù", latex: "\\downarrow", preview: "↓", category: .arrows),
        MathSymbolTemplate(name: "Inclusion", nameIt: "Inclusione", latex: "\\hookrightarrow", preview: "↪", category: .arrows),
        MathSymbolTemplate(name: "Surjection", nameIt: "Suriezione", latex: "\\twoheadrightarrow", preview: "↠", category: .arrows),
        MathSymbolTemplate(name: "Labeled Arrow", nameIt: "Freccia etichettata", latex: "\\xrightarrow{f}", preview: "—f→", category: .arrows),
        MathSymbolTemplate(name: "Long Right Arrow", nameIt: "Freccia lunga", latex: "\\longrightarrow", preview: "⟶", category: .arrows),

        // Logic (14)
        MathSymbolTemplate(name: "For All", nameIt: "Per ogni", latex: "\\forall", preview: "∀", category: .logic),
        MathSymbolTemplate(name: "There Exists", nameIt: "Esiste", latex: "\\exists", preview: "∃", category: .logic),
        MathSymbolTemplate(name: "Does Not Exist", nameIt: "Non esiste", latex: "\\nexists", preview: "∄", category: .logic),
        MathSymbolTemplate(name: "Unique Exists", nameIt: "Esiste unico", latex: "\\exists!", preview: "∃!", category: .logic),
        MathSymbolTemplate(name: "Not", nameIt: "Negazione", latex: "\\neg", preview: "¬", category: .logic),
        MathSymbolTemplate(name: "And", nameIt: "Congiunzione", latex: "\\land", preview: "∧", category: .logic),
        MathSymbolTemplate(name: "Or", nameIt: "Disgiunzione", latex: "\\lor", preview: "∨", category: .logic),
        MathSymbolTemplate(name: "Tautology", nameIt: "Vero", latex: "\\top", preview: "⊤", category: .logic),
        MathSymbolTemplate(name: "Contradiction", nameIt: "Falso", latex: "\\bot", preview: "⊥", category: .logic),
        MathSymbolTemplate(name: "Proves", nameIt: "Dimostra", latex: "\\vdash", preview: "⊢", category: .logic),
        MathSymbolTemplate(name: "Models", nameIt: "Soddisfa", latex: "\\models", preview: "⊨", category: .logic),
        MathSymbolTemplate(name: "Therefore", nameIt: "Quindi", latex: "\\therefore", preview: "∴", category: .logic),
        MathSymbolTemplate(name: "Because", nameIt: "Poiché", latex: "\\because", preview: "∵", category: .logic),
        MathSymbolTemplate(name: "QED", nameIt: "CVD", latex: "\\blacksquare", preview: "∎", category: .logic),

        // Sets (24)
        MathSymbolTemplate(name: "Element Of", nameIt: "Appartiene", latex: "\\in", preview: "∈", category: .sets),
        MathSymbolTemplate(name: "Not Element Of", nameIt: "Non appartiene", latex: "\\notin", preview: "∉", category: .sets),
        MathSymbolTemplate(name: "Contains", nameIt: "Contiene", latex: "\\ni", preview: "∋", category: .sets),
        MathSymbolTemplate(name: "Proper Subset", nameIt: "Sottoins. proprio", latex: "\\subset", preview: "⊂", category: .sets),
        MathSymbolTemplate(name: "Subset", nameIt: "Sottoinsieme", latex: "\\subseteq", preview: "⊆", category: .sets),
        MathSymbolTemplate(name: "Not Subset", nameIt: "Non sottoinsieme", latex: "\\nsubseteq", preview: "⊈", category: .sets),
        MathSymbolTemplate(name: "Proper Superset", nameIt: "Sovrains. proprio", latex: "\\supset", preview: "⊃", category: .sets),
        MathSymbolTemplate(name: "Superset", nameIt: "Sovrainsieme", latex: "\\supseteq", preview: "⊇", category: .sets),
        MathSymbolTemplate(name: "Union", nameIt: "Unione", latex: "\\cup", preview: "∪", category: .sets),
        MathSymbolTemplate(name: "Intersection", nameIt: "Intersezione", latex: "\\cap", preview: "∩", category: .sets),
        MathSymbolTemplate(name: "Big Union", nameIt: "Grande unione", latex: "\\bigcup_{i=1}^{n}", preview: "⋃", category: .sets),
        MathSymbolTemplate(name: "Big Intersection", nameIt: "Grande intersez.", latex: "\\bigcap_{i=1}^{n}", preview: "⋂", category: .sets),
        MathSymbolTemplate(name: "Set Difference", nameIt: "Differenza", latex: "\\setminus", preview: "∖", category: .sets),
        MathSymbolTemplate(name: "Empty Set", nameIt: "Insieme vuoto", latex: "\\emptyset", preview: "∅", category: .sets),
        MathSymbolTemplate(name: "Power Set", nameIt: "Insieme parti", latex: "\\mathcal{P}", preview: "𝒫", category: .sets),
        MathSymbolTemplate(name: "Set Builder", nameIt: "Notazione insieme", latex: "\\{x \\mid P(x)\\}", preview: "{x | P(x)}", category: .sets),
        MathSymbolTemplate(name: "Natural Numbers", nameIt: "Numeri naturali", latex: "\\mathbb{N}", preview: "ℕ", category: .sets),
        MathSymbolTemplate(name: "Integers", nameIt: "Numeri interi", latex: "\\mathbb{Z}", preview: "ℤ", category: .sets),
        MathSymbolTemplate(name: "Rationals", nameIt: "Numeri razionali", latex: "\\mathbb{Q}", preview: "ℚ", category: .sets),
        MathSymbolTemplate(name: "Real Numbers", nameIt: "Numeri reali", latex: "\\mathbb{R}", preview: "ℝ", category: .sets),
        MathSymbolTemplate(name: "Complex Numbers", nameIt: "Numeri complessi", latex: "\\mathbb{C}", preview: "ℂ", category: .sets),
        MathSymbolTemplate(name: "Field", nameIt: "Campo", latex: "\\mathbb{F}", preview: "𝔽", category: .sets),
        MathSymbolTemplate(name: "Probability", nameIt: "Probabilità", latex: "\\mathbb{P}", preview: "ℙ", category: .sets),
        MathSymbolTemplate(name: "Expectation", nameIt: "Valore atteso", latex: "\\mathbb{E}", preview: "𝔼", category: .sets),

        // Calculus (23)
        MathSymbolTemplate(name: "Limit", nameIt: "Limite", latex: "\\lim_{x \\to c}", preview: "lim", category: .calculus),
        MathSymbolTemplate(name: "Integral", nameIt: "Integrale", latex: "\\int", preview: "∫", category: .calculus),
        MathSymbolTemplate(name: "Definite Integral", nameIt: "Integrale definito", latex: "\\int_{a}^{b}", preview: "∫ₐᵇ", category: .calculus),
        MathSymbolTemplate(name: "Double Integral", nameIt: "Integrale doppio", latex: "\\iint", preview: "∬", category: .calculus),
        MathSymbolTemplate(name: "Triple Integral", nameIt: "Integrale triplo", latex: "\\iiint", preview: "∭", category: .calculus),
        MathSymbolTemplate(name: "Contour Integral", nameIt: "Integrale di linea", latex: "\\oint", preview: "∮", category: .calculus),
        MathSymbolTemplate(name: "Summation", nameIt: "Sommatoria", latex: "\\sum_{i=1}^{n}", preview: "∑", category: .calculus),
        MathSymbolTemplate(name: "Product", nameIt: "Produttoria", latex: "\\prod_{i=1}^{n}", preview: "∏", category: .calculus),
        MathSymbolTemplate(name: "Derivative", nameIt: "Derivata", latex: "\\frac{d}{dx}", preview: "d / dx", category: .calculus),
        MathSymbolTemplate(name: "Second Derivative", nameIt: "Derivata seconda", latex: "\\frac{d^{2}}{dx^{2}}", preview: "d² / dx²", category: .calculus),
        MathSymbolTemplate(name: "Partial", nameIt: "Parziale", latex: "\\partial", preview: "∂", category: .calculus),
        MathSymbolTemplate(name: "Partial Derivative", nameIt: "Derivata parziale", latex: "\\frac{\\partial}{\\partial x}", preview: "∂ / ∂x", category: .calculus),
        MathSymbolTemplate(name: "Nabla", nameIt: "Nabla", latex: "\\nabla", preview: "∇", category: .calculus),
        MathSymbolTemplate(name: "Laplacian", nameIt: "Laplaciano", latex: "\\nabla^{2}", preview: "∇²", category: .calculus),
        MathSymbolTemplate(name: "Time Deriv.", nameIt: "Derivata t", latex: "\\dot{x}", preview: "ẋ", category: .calculus),
        MathSymbolTemplate(name: "2nd Time Deriv.", nameIt: "Derivata 2ª t", latex: "\\ddot{x}", preview: "ẍ", category: .calculus),
        MathSymbolTemplate(name: "Supremum", nameIt: "Estremo superiore", latex: "\\sup", preview: "sup", category: .calculus),
        MathSymbolTemplate(name: "Infimum", nameIt: "Estremo inferiore", latex: "\\inf", preview: "inf", category: .calculus),
        MathSymbolTemplate(name: "Limit Superior", nameIt: "Limite superiore", latex: "\\limsup", preview: "lim sup", category: .calculus),
        MathSymbolTemplate(name: "Limit Inferior", nameIt: "Limite inferiore", latex: "\\liminf", preview: "lim inf", category: .calculus),
        MathSymbolTemplate(name: "Max", nameIt: "Massimo", latex: "\\max", preview: "max", category: .calculus),
        MathSymbolTemplate(name: "Min", nameIt: "Minimo", latex: "\\min", preview: "min", category: .calculus),
        MathSymbolTemplate(name: "Sequence", nameIt: "Successione", latex: "(x_n)_{n=1}^{\\infty}", preview: "(xₙ)", category: .calculus),

        // Matrices (13)
        MathSymbolTemplate(name: "2x2 Matrix", nameIt: "Matrice 2x2", latex: "$$\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}$$", preview: "(a b / c d)", category: .matrices),
        MathSymbolTemplate(name: "3x3 Matrix", nameIt: "Matrice 3x3", latex: "$$\\begin{pmatrix} a & b & c \\\\ d & e & f \\\\ g & h & i \\end{pmatrix}$$", preview: "3×3 ( )", category: .matrices),
        MathSymbolTemplate(name: "Bracket Matrix", nameIt: "Matrice quadra", latex: "$$\\begin{bmatrix} a & b \\\\ c & d \\end{bmatrix}$$", preview: "[a b / c d]", category: .matrices),
        MathSymbolTemplate(name: "Determinant", nameIt: "Determinante", latex: "$$\\begin{vmatrix} a & b \\\\ c & d \\end{vmatrix}$$", preview: "|a b / c d|", category: .matrices),
        MathSymbolTemplate(name: "Identity Matrix", nameIt: "Matrice identità", latex: "$$\\begin{pmatrix} 1 & 0 \\\\ 0 & 1 \\end{pmatrix}$$", preview: "(1 0 / 0 1)", category: .matrices),
        MathSymbolTemplate(name: "Column Vector", nameIt: "Vettore colonna", latex: "$$\\begin{pmatrix} x_1 \\\\ x_2 \\\\ \\vdots \\\\ x_n \\end{pmatrix}$$", preview: "(x₁ ⋮ xₙ)", category: .matrices),
        MathSymbolTemplate(name: "Piecewise", nameIt: "A tratti", latex: "$$\\begin{cases} a & x \\ge 0 \\\\ b & x < 0 \\end{cases}$$", preview: "{ a, b", category: .matrices),
        MathSymbolTemplate(name: "Aligned", nameIt: "Allineate", latex: "$$\\begin{aligned} a &= b \\\\ c &= d \\end{aligned}$$", preview: "a = b / c = d", category: .matrices),
        MathSymbolTemplate(name: "Transpose", nameIt: "Trasposta", latex: "A^{\\top}", preview: "Aᵀ", category: .matrices),
        MathSymbolTemplate(name: "Inverse", nameIt: "Inversa", latex: "A^{-1}", preview: "A⁻¹", category: .matrices),
        MathSymbolTemplate(name: "Trace", nameIt: "Traccia", latex: "\\operatorname{tr}(A)", preview: "tr(A)", category: .matrices),
        MathSymbolTemplate(name: "Rank", nameIt: "Rango", latex: "\\operatorname{rank}(A)", preview: "rank(A)", category: .matrices),
        MathSymbolTemplate(name: "Kernel", nameIt: "Nucleo", latex: "\\ker(T)", preview: "ker(T)", category: .matrices),

        // Greek (36)
        MathSymbolTemplate(name: "Alpha", nameIt: "Alfa", latex: "\\alpha", preview: "α", category: .greek),
        MathSymbolTemplate(name: "Beta", nameIt: "Beta", latex: "\\beta", preview: "β", category: .greek),
        MathSymbolTemplate(name: "Gamma", nameIt: "Gamma", latex: "\\gamma", preview: "γ", category: .greek),
        MathSymbolTemplate(name: "Delta", nameIt: "Delta", latex: "\\delta", preview: "δ", category: .greek),
        MathSymbolTemplate(name: "Epsilon", nameIt: "Epsilon", latex: "\\epsilon", preview: "ϵ", category: .greek),
        MathSymbolTemplate(name: "Varepsilon", nameIt: "Epsilon (var)", latex: "\\varepsilon", preview: "ε", category: .greek),
        MathSymbolTemplate(name: "Zeta", nameIt: "Zeta", latex: "\\zeta", preview: "ζ", category: .greek),
        MathSymbolTemplate(name: "Eta", nameIt: "Eta", latex: "\\eta", preview: "η", category: .greek),
        MathSymbolTemplate(name: "Theta", nameIt: "Teta", latex: "\\theta", preview: "θ", category: .greek),
        MathSymbolTemplate(name: "Iota", nameIt: "Iota", latex: "\\iota", preview: "ι", category: .greek),
        MathSymbolTemplate(name: "Kappa", nameIt: "Kappa", latex: "\\kappa", preview: "κ", category: .greek),
        MathSymbolTemplate(name: "Lambda", nameIt: "Lambda", latex: "\\lambda", preview: "λ", category: .greek),
        MathSymbolTemplate(name: "Mu", nameIt: "Mi", latex: "\\mu", preview: "μ", category: .greek),
        MathSymbolTemplate(name: "Nu", nameIt: "Ni", latex: "\\nu", preview: "ν", category: .greek),
        MathSymbolTemplate(name: "Xi", nameIt: "Xi", latex: "\\xi", preview: "ξ", category: .greek),
        MathSymbolTemplate(name: "Pi", nameIt: "Pi greco", latex: "\\pi", preview: "π", category: .greek),
        MathSymbolTemplate(name: "Rho", nameIt: "Ro", latex: "\\rho", preview: "ρ", category: .greek),
        MathSymbolTemplate(name: "Sigma", nameIt: "Sigma", latex: "\\sigma", preview: "σ", category: .greek),
        MathSymbolTemplate(name: "Tau", nameIt: "Tau", latex: "\\tau", preview: "τ", category: .greek),
        MathSymbolTemplate(name: "Upsilon", nameIt: "Ipsilon", latex: "\\upsilon", preview: "υ", category: .greek),
        MathSymbolTemplate(name: "Phi", nameIt: "Fi", latex: "\\phi", preview: "ϕ", category: .greek),
        MathSymbolTemplate(name: "Varphi", nameIt: "Fi (var)", latex: "\\varphi", preview: "φ", category: .greek),
        MathSymbolTemplate(name: "Chi", nameIt: "Chi", latex: "\\chi", preview: "χ", category: .greek),
        MathSymbolTemplate(name: "Psi", nameIt: "Psi", latex: "\\psi", preview: "ψ", category: .greek),
        MathSymbolTemplate(name: "Omega", nameIt: "Omega", latex: "\\omega", preview: "ω", category: .greek),
        MathSymbolTemplate(name: "Capital Gamma", nameIt: "Gamma maiusc.", latex: "\\Gamma", preview: "Γ", category: .greek),
        MathSymbolTemplate(name: "Capital Delta", nameIt: "Delta maiusc.", latex: "\\Delta", preview: "Δ", category: .greek),
        MathSymbolTemplate(name: "Capital Theta", nameIt: "Teta maiusc.", latex: "\\Theta", preview: "Θ", category: .greek),
        MathSymbolTemplate(name: "Capital Lambda", nameIt: "Lambda maiusc.", latex: "\\Lambda", preview: "Λ", category: .greek),
        MathSymbolTemplate(name: "Capital Xi", nameIt: "Xi maiusc.", latex: "\\Xi", preview: "Ξ", category: .greek),
        MathSymbolTemplate(name: "Capital Pi", nameIt: "Pi maiusc.", latex: "\\Pi", preview: "Π", category: .greek),
        MathSymbolTemplate(name: "Capital Sigma", nameIt: "Sigma maiusc.", latex: "\\Sigma", preview: "Σ", category: .greek),
        MathSymbolTemplate(name: "Capital Upsilon", nameIt: "Ipsilon maiusc.", latex: "\\Upsilon", preview: "Υ", category: .greek),
        MathSymbolTemplate(name: "Capital Phi", nameIt: "Fi maiusc.", latex: "\\Phi", preview: "Φ", category: .greek),
        MathSymbolTemplate(name: "Capital Psi", nameIt: "Psi maiusc.", latex: "\\Psi", preview: "Ψ", category: .greek),
        MathSymbolTemplate(name: "Capital Omega", nameIt: "Omega maiusc.", latex: "\\Omega", preview: "Ω", category: .greek)
    ]

    public static func filter(category: MathSymbolCategory, query: String) -> [MathSymbolTemplate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { item in
            let matchesCategory = (category == .all || item.category == category)
            guard matchesCategory else { return false }
            guard !trimmed.isEmpty else { return true }
            return item.name.lowercased().contains(trimmed)
                || item.nameIt.lowercased().contains(trimmed)
                || item.latex.lowercased().contains(trimmed)
                || item.preview.lowercased().contains(trimmed)
        }
    }
}

/// Clean toolbar `.popover` (`⌘K`) for inserting mathematical LaTeX templates into the active card field.
public struct MathSymbolPopover: View {
    public let activeFieldLabel: String
    public let l10n: L10n
    public let onInsert: (String) -> Void

    @State private var selectedCategory: MathSymbolCategory = .all
    @State private var searchQuery: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private let columns = [
        GridItem(.flexible(), spacing: LunarTokens.space2),
        GridItem(.flexible(), spacing: LunarTokens.space2),
        GridItem(.flexible(), spacing: LunarTokens.space2)
    ]

    public init(activeFieldLabel: String, l10n: L10n = L10n(.en), onInsert: @escaping (String) -> Void) {
        self.activeFieldLabel = activeFieldLabel
        self.l10n = l10n
        self.onInsert = onInsert
    }

    public var body: some View {
        let items = MathSymbolCatalog.filter(category: selectedCategory, query: searchQuery)

        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack {
                Text(l10n.insertSymbolTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(l10n.insertIntoField(activeFieldLabel))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            LunarGlassSearchField(
                text: $searchQuery,
                prompt: l10n.searchSymbolsPlaceholder,
                compact: true,
                accessibilityLabel: l10n.searchSymbolsPlaceholder
            )

            SymbolCategoryWrapLayout(horizontalSpacing: LunarTokens.space1, verticalSpacing: LunarTokens.space1) {
                ForEach(MathSymbolCategory.allCases) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category.label(in: l10n))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: true)
                            .padding(.horizontal, LunarTokens.space2)
                            .padding(.vertical, 4)
                            .background(
                                selectedCategory == category
                                    ? Color.primary.opacity(0.12)
                                    : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .foregroundStyle(
                                selectedCategory == category
                                    ? .primary
                                    : .secondary
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            ScrollView {
                if items.isEmpty {
                    ContentUnavailableView(
                        l10n.noMatchingSymbolsTitle,
                        systemImage: "function",
                        description: Text(l10n.noMatchingSymbolsDescription)
                    )
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    LazyVGrid(columns: columns, spacing: LunarTokens.space2) {
                        ForEach(items) { item in
                            SymbolTemplateCell(item: item, l10n: l10n) {
                                onInsert(item.insertionText)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .frame(height: 280)
        }
        .padding(LunarTokens.space4)
        .frame(width: 420)
    }
}

private struct SymbolTemplateCell: View {
    let item: MathSymbolTemplate
    let l10n: L10n
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: LunarTokens.space1) {
                Text(item.preview)
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: 24)

                Text(item.localizedName(in: l10n))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, LunarTokens.space2)
            .padding(.vertical, LunarTokens.space2)
            .frame(maxWidth: .infinity)
            .background(
                Color.primary.opacity(isHovered ? 0.08 : 0.03),
                in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                    .strokeBorder(LunarTokens.hairlineBorder(), lineWidth: 1)
            }
        }
        .buttonStyle(LunarGhostButtonStyle())
        .onHover { isHovered = $0 }
        .help(item.latex)
    }
}

/// Flow-wrapping row layout for category filter pills inside the fixed-width popover.
internal struct SymbolCategoryWrapLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    static func computeFrames(
        for sizes: [CGSize],
        maxWidth: CGFloat,
        horizontalSpacing: CGFloat,
        verticalSpacing: CGFloat
    ) -> (frames: [CGRect], totalSize: CGSize) {
        guard !sizes.isEmpty else { return ([], .zero) }
        let limit = (maxWidth.isFinite && maxWidth > 0) ? maxWidth : .infinity

        var frames: [CGRect] = []
        frames.reserveCapacity(sizes.count)

        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for size in sizes {
            if x > 0 && x + size.width > limit {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + horizontalSpacing
        }

        return (frames, CGSize(width: usedWidth, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let result = Self.computeFrames(
            for: sizes,
            maxWidth: proposal.width ?? .infinity,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        )
        return CGSize(width: proposal.width ?? result.totalSize.width, height: result.totalSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let result = Self.computeFrames(
            for: sizes,
            maxWidth: bounds.width,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        )
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}
