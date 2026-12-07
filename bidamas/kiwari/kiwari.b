@moduledoc """
kiwari (木割): one grammar spec, every syntax artifact emitted from it.

木割 is the proportioning rule-book of Japanese carpentry: every member's
dimensions derive from one base module, so no two pieces of the house can
disagree. A grammar is the member most often cut twice: once in the
compiler's parser and again in an editor's grammar, with nothing holding the
two equal. Here it is cut once. A grammar is data, built with the vocabulary
below; every artifact a tool wants is rendered from that one value:

  grammar.js         tree_sitter_js(g)      the tree-sitter grammar
  tree-sitter.json   tree_sitter_json(g)    its metadata
  highlights.scm     highlights(g)          from rule and field roles
  folds.scm          folds(g)               from the rules a closer ends
  indents.scm        indents(g)             the same rules, closers, arms
  locals.scm         locals(g)              from scopes and definitions
  injections.scm     injections(g)          from the injections it declares
  *.kiwari.json     spec_json(g)           operators, keywords and each
                                            rule's lowering, for Rust
  *.lark            lark(canonical(g))     the canonical grammar, for Lark
  *.gbnf            gbnf(canonical(g))     the canonical grammar, for
                                            llama.cpp and llguidance

Each rule carries how its node LOWERS to the language's tree (a template:
`["list", ["sym", "define"], ["field", "name"], …]`), so the spec says what
a construct means beside how it parses. blue's own grammar is `blue()`, and
blue-lang-kiwari's differential holds the parser emitted from it to blue's
parser on every corpus file and every prefix of one.

Grammar nodes are maps with a `kind`, made only by the constructors here, so
each renderer arm sits beside the constructor it reads.

    parts(choice([])) #=> []
"""

use("retsu", %i[concat_lists contains first flat_map is_empty last size])
use("shuugou", [:as_set])

# ── the vocabulary ─────────────────────────────────────────────────────────

@doc """
seq: items in order.
"""
def seq(items)
  {kind: :seq, items:}
end

@doc """
choice: exactly one of the items.

    choice([]) #=> {kind: :choice, items: []}
"""
def choice(items)
  {kind: :choice, items:}
end

@doc """
rep: zero or more of an item.

    rep(lit("a")) #=> {kind: :rep, item: lit("a")}
"""
def rep(item)
  {kind: :rep, item:}
end

def rep1(item)
  {kind: :rep1, item:}
end

@doc """
opt: an item or nothing.
"""
def opt(item)
  {kind: :opt, item:}
end

@doc """
lit: A literal token: the exact text.
"""
def lit(text)
  {kind: :lit, text:}
end

@doc """
pat: A pattern token: a regular expression in tree-sitter's dialect.
"""
def pat(source)
  {kind: :pat, source:}
end

def ref(name)
  {kind: :ref, name:}
end

@doc """
field: name a part of a node.
"""
def field(name, item)
  {kind: :field, name:, item:, role: "", defines: ""}
end

@doc """
painted: A field whose node is painted `role` (a tree-sitter capture name) and, when
`defines` is not "", names a local of that kind.
"""
def painted(name, item, role, defines)
  {kind: :field, name:, item:, role:, defines:}
end

@doc """
painted_as: A field painted `role` on the named kinds listed, for an item that is a
hidden choice (a callee may be any postfix chain; only a name is painted).
"""
def painted_as(name, item, kinds, role)
  {kind: :field, name:, item:, role:, defines: "", kinds:}
end

@doc """
painted_kinds: The kinds a field's role or definition applies to.
"""
def painted_kinds(f)
  if f[:kinds].nil?
    kinds_of(f[:item])
  else
    f[:kinds]
  end
end

def alias(item, name)
  {kind: :alias, item:, name:}
end

def token(item)
  {kind: :token, item:}
end

def immediate(item)
  {kind: :immediate, item:}
end

@doc """
prec_with: A precedence wrapper with its associativity named: `:none`, `:left` or `:right`.

    prec_with(:left, 2, lit("a")) #=> prec_left(2, lit("a"))
"""
def prec_with(assoc, n, item)
  {kind: :prec, assoc:, level: n, item:}
end

def prec(n, item)
  prec_with(:none, n, item)
end

def prec_left(n, item)
  prec_with(:left, n, item)
end

def prec_right(n, item)
  prec_with(:right, n, item)
end

@doc """
rule: A rule: its name, its body, and how its node lowers (nil for a hidden rule,
whose node never appears, or for a part only its parent's template reads).
"""
def rule(name, body, lower)
  {name:, body:, lower:, role: "", arm: false, scope: false, reference: false}
end

@doc """
with: The same rule, with `key` set: `role` (paint the whole node), `arm` (a
branch of the form around it, as `else` is), `scope` (opens a local scope),
`reference` (names a local).
"""
def with(r, key, value)
  assoc(r, key, value)
end

def hidden?(name)
  starts_with?(name, "_")
end

# ── reading a grammar ──────────────────────────────────────────────────────

def parts(e)
  k = e[:kind]
  if k == :seq or k == :choice
    e[:items]
  elsif k == :lit or k == :pat or k == :ref
    []
  else
    [e[:item]]
  end
end

def literals_of(e)
  if e[:kind] == :lit
    [e[:text]]
  else
    flat_map(parts(e), literals_of)
  end
end

@doc """
literals: Every literal token the grammar's rules use, once each.

    literals({rules: []}) #=> []
"""
def literals(g)
  distinct(flat_map(g[:rules], (r) -> literals_of(r[:body])))
end

def fields_of(e)
  here = if e[:kind] == :field
    [e]
  else
    []
  end
  concat_lists(here, flat_map(parts(e), fields_of))
end

@doc """
kinds_of: The named node kinds a field's item can be: a visible rule it refers to, or
the name it is aliased to.
"""
def kinds_of(e)
  k = e[:kind]
  if k == :ref
    if hidden?(e[:name])
      []
    else
      [e[:name]]
    end
  elsif k == :alias
    [e[:name]]
  elsif k == :lit or k == :pat
    []
  else
    flat_map(parts(e), kinds_of)
  end
end

def aliases_of(e)
  here = if e[:kind] == :alias and e[:item][:kind] == :ref
    [[e[:item][:name], e[:name]]]
  else
    []
  end
  concat_lists(here, flat_map(parts(e), aliases_of))
end

@doc """
node_name: The name a rule's node carries in a tree: its own, or for a hidden rule the
name it is aliased to, or nil when it never appears as a node.
"""
def node_name(g, r)
  if hidden?(r[:name])
    found = filter(
      (a) -> first(a) == r[:name],
      flat_map(g[:rules], (x) -> aliases_of(x[:body]))
    )
    if is_empty(found)
      nil
    else
      first(found)[1]
    end
  else
    r[:name]
  end
end

@doc """
field_patterns: One pattern per field with `key` set, over every rule its node can carry.
"""
def field_patterns(g, key, line)
  distinct(
    flat_map(
      g[:rules],
      fn(r)
        name = node_name(g, r)
        if name.nil?
          []
        else
          flat_map(
            filter((f) -> get(f, key) != "", fields_of(r[:body])),
            (f) -> map((kind) -> line(name, f, kind), painted_kinds(f))
          )
        end
      end
    )
  )
end

@doc """
bare: The body with precedence wrappers taken off.
"""
def bare(e)
  if e[:kind] == :prec
    bare(e[:item])
  else
    e
  end
end

def first_lit(r)
  b = bare(r[:body])
  if b[:kind] == :seq and first(b[:items])[:kind] == :lit
    first(b[:items])[:text]
  end
end

@doc """
closer: The literal that closes a rule, if its body opens with a literal and ends in
one of `closers`.
"""
def closer(g, r)
  b = bare(r[:body])
  if b[:kind] == :seq and first(b[:items])[:kind] == :lit
    t = last(b[:items])
    if t[:kind] == :lit and contains(g[:closers], t[:text])
      t[:text]
    end
  end
end

def visible(g)
  filter((r) -> not hidden?(r[:name]), g[:rules])
end

@doc """
literal_roles: The role of every literal: a keyword's, an operator's or punctuation's. A
literal with no row is returned by `unpainted`, and the renderers refuse a
grammar that has one, so a new token cannot ship without a decision.
"""
def literal_roles(g)
  concat_lists(
    concat_lists(g[:keywords_painted], g[:punctuation]),
    map((op) -> [op, "operator"], operator_spellings(g))
  )
end

def operator_spellings(g)
  concat_lists(
    flat_map(
      concat_lists(g[:infix], g[:unary]),
      (row) -> concat_lists([row[:op]], row[:aliases])
    ),
    pipe_spellings(g[:pipe])
  )
end

def pipe_spellings(pipe)
  if pipe.nil?
    []
  else
    [pipe[:op]]
  end
end

def role_of_literal(g, text)
  row = filter((r) -> first(r) == text, literal_roles(g))
  if is_empty(row)
    nil
  else
    first(row)[1]
  end
end

def unpainted(g)
  filter((t) -> role_of_literal(g, t).nil?, literals(g))
end

def checked(g)
  bad = unpainted(g)
  if is_empty(bad)
    g
  else
    raise(:kiwari_unpainted, "literals with no role: #{join(bad, " ")}")
  end
end

# ── tree-sitter: grammar.js ────────────────────────────────────────────────

def js_string(s)
  "'#{replace(replace(replace(s, "\\", "\\\\"), "'", "\\'"), line_break, "\\n")}'"
end

def js(e)
  k = e[:kind]
  if k == :seq
    "seq(#{join(map(js, e[:items]), ", ")})"
  elsif k == :choice
    "choice(#{join(map(js, e[:items]), ", ")})"
  elsif k == :rep
    "repeat(#{js(e[:item])})"
  elsif k == :rep1
    "repeat1(#{js(e[:item])})"
  elsif k == :opt
    "optional(#{js(e[:item])})"
  elsif k == :lit
    js_string(e[:text])
  elsif k == :pat
    "/#{replace(e[:source], "/", "\\/")}/u"
  elsif k == :ref
    "$.#{e[:name]}"
  elsif k == :field
    "field(#{js_string(e[:name])}, #{js(e[:item])})"
  elsif k == :alias
    "alias(#{js(e[:item])}, $.#{e[:name]})"
  elsif k == :token
    "token(#{js(e[:item])})"
  elsif k == :immediate
    "token.immediate(#{js(e[:item])})"
  elsif e[:assoc] == :left
    "prec.left(#{to_s(e[:level])}, #{js(e[:item])})"
  elsif e[:assoc] == :right
    "prec.right(#{to_s(e[:level])}, #{js(e[:item])})"
  else
    "prec(#{to_s(e[:level])}, #{js(e[:item])})"
  end
end

def generated_by(comment)
  "#{comment} Generated from bidamas/kiwari by gen/kiwari/. Edit the spec and run `nix run .#regen`."
end

def conflict_lines(conflicts)
  if conflicts.nil? or is_empty(conflicts)
    []
  else
    sets = map((c) -> "[#{join(map((n) -> "$.#{n}", c), ", ")}]", conflicts)
    ["  conflicts: $ => [#{join(sets, ", ")}],"]
  end
end

def tree_sitter_js(grammar)
  g = checked(grammar)
  rules = map((r) -> "    #{r[:name]}: $ => #{js(r[:body])},", g[:rules])
  lines = concat_lists(
    [
      generated_by("//"),
      "module.exports = grammar({",
      "  name: #{js_string(g[:name])},",
      "  word: $ => $.#{g[:word]},",
      "  extras: $ => [#{join(map(js, g[:extras]), ", ")}],"
    ],
    concat_lists(conflict_lines(g[:conflicts]), ["  rules: {"])
  )
  all_lines = concat_lists(lines, concat_lists(rules, ["  },", "});", ""]))
  join(all_lines, line_break)
end

def tree_sitter_json(g)
  json_stringify(
    {
      grammars: [
        {
          name: g[:name],
          camelcase: g[:camelcase],
          scope: g[:scope],
          path: ".",
          "file-types" => g[:file_types]
        }
      ],
      metadata: {
        version: g[:version],
        license: "MIT",
        description: g[:description],
        links: {repository: g[:repository]}
      }
    }
  )
end

# ── tree-sitter: queries ───────────────────────────────────────────────────

def scm_string(s)
  "\"#{replace(replace(s, "\\", "\\\\"), "\"", "\\\"")}\""
end

def query_lines(header, body)
  join(
    concat_lists([generated_by(";"), header], concat_lists(body, [""])),
    line_break
  )
end

@doc """
literal_groups: One line per role, its literals in brackets, in the order roles first appear.
"""
def literal_groups(g, roles)
  painted_lits = filter(
    (t) -> contains(roles, role_of_literal(g, t)),
    literals(g)
  )
  in_order = distinct(map((t) -> role_of_literal(g, t), painted_lits))
  map(
    fn(role)
      lits = filter((t) -> role_of_literal(g, t) == role, painted_lits)
      "[#{join(map(scm_string, lits), " ")}] @#{role}"
    end,
    in_order
  )
end

def literal_role_names(g)
  filter((r) -> r != "", distinct(map((row) -> row[1], literal_roles(g))))
end

def highlights(grammar)
  g = checked(grammar)
  whole = map(
    (r) -> "(#{r[:name]}) @#{r[:role]}",
    filter((r) -> r[:role] != "", g[:rules])
  )
  fielded = field_patterns(
    g,
    :role,
    (node, f, kind) -> "(#{node} #{f[:name]}: (#{kind}) @#{f[:role]})"
  )
  query_lines(
    "; The general first: neovim lets the last matching pattern win.",
    concat_lists(
      concat_lists(whole, fielded),
      literal_groups(g, literal_role_names(g))
    )
  )
end

def closed_rules(g)
  filter((r) -> closer(g, r) != nil, visible(g))
end

def node_list(rules)
  "[#{join(map((r) -> "(#{r[:name]})", rules), " ")}]"
end

def folds(grammar)
  g = checked(grammar)
  query_lines(
    "; Every form a closer ends.",
    ["#{node_list(closed_rules(g))} @fold"]
  )
end

def indents(grammar)
  g = checked(grammar)
  closers = map(scm_string, g[:closers])
  arms = map((r) -> scm_string(first_lit(r)), filter((r) -> r[:arm], g[:rules]))
  query_lines(
    "; A closed form indents its inside; its closer and its arms dedent.",
    [
      "#{node_list(closed_rules(g))} @indent.begin",
      "[#{join(closers, " ")}] @indent.end",
      "[#{join(concat_lists(closers, arms), " ")}] @indent.branch",
      "(comment) @indent.auto"
    ]
  )
end

def locals(grammar)
  g = checked(grammar)
  scopes = map(
    (r) -> "(#{r[:name]}) @local.scope",
    filter((r) -> r[:scope], g[:rules])
  )
  definitions = field_patterns(
    g,
    :defines,
    fn(node, f, kind)
      "(#{node} #{f[:name]}: (#{kind}) @local.definition.#{f[:defines]})"
    end
  )
  references = map(
    (r) -> "(#{r[:name]}) @local.reference",
    filter((r) -> r[:reference], g[:rules])
  )
  query_lines(
    "; Scopes, the names they define, and the names that refer.",
    concat_lists(concat_lists(scopes, definitions), references)
  )
end

@doc """
inject: An injection: the nodes whose text is another language's source, the
parent they must sit in (nil for anywhere), the language, and its settings:
`combined` parses every match in a file as one document, `skip` drops that
many leading characters of the node.

    inject(["a"], nil, "markdown", {})[:language] #=> "markdown"
"""
def inject(nodes, within, language, settings)
  {nodes:, within:, language:, settings:}
end

@doc """
node_names: The name of every node a grammar's rules make.

    node_names(tiny([rule("word", pat("a"), nil)], [])) #=> ["word"]
"""
def node_names(g)
  filter((n) -> not n.nil?, map((r) -> node_name(g, r), g[:rules]))
end

@doc """
injection_nodes: The query pattern for `nodes`: bare for one, a choice for more.

    injection_nodes(["a"]) #=> "(a)"
    injection_nodes(["a", "b"]) #=> "[(a) (b)]"
"""
def injection_nodes(nodes)
  if size(nodes) == 1
    "(#{first(nodes)})"
  else
    "[#{join(map((n) -> "(#{n})", nodes), " ")}]"
  end
end

@doc """
injection_line: One injection as one query pattern, its parent, offset and
combination each written only when the injection states it.

    injection_line(inject(["a"], nil, "blue", {})) #=> "((a) @injection.content (#set! injection.language \"blue\"))"
"""
def injection_line(i)
  captured = "#{injection_nodes(i[:nodes])} @injection.content"
  pattern = if i[:within].nil?
    captured
  else
    "(#{i[:within]} #{captured})"
  end
  settings = i[:settings]
  skip = if settings[:skip].nil?
    []
  else
    ["(#offset! @injection.content 0 #{to_s(settings[:skip])} 0 0)"]
  end
  combined = if settings[:combined] == true
    ["(#set! injection.combined)"]
  else
    []
  end
  parts = append(
    [pattern],
    skip,
    ["(#set! injection.language #{scm_string(i[:language])})"],
    combined
  )
  "(#{join(parts, " ")})"
end

@doc """
injections: One pattern per injection the grammar declares. A node no rule makes is
refused, so an injection cannot outlive the rule it reads.

    contains?(injections(blue), "injection.language \"markdown\"") #=> true
"""
def injections(grammar)
  g = checked(grammar)
  rows = if g[:injections].nil?
    []
  else
    g[:injections]
  end
  known = node_names(g)
  named = flat_map(
    rows,
    fn(i)
      if i[:within].nil?
        i[:nodes]
      else
        concat_lists([i[:within]], i[:nodes])
      end
    end
  )
  unknown = filter((n) -> not member?(n, known), distinct(named))
  if not is_empty(unknown)
    raise(:kiwari_injection, "injections name no node: #{join(unknown, " ")}")
  end
  query_lines(
    "; Text that is another language's source: a doc's prose is Markdown, its examples blue.",
    map(injection_line, rows)
  )
end

# ── the spec for Rust ──────────────────────────────────────────────────────

def spec_json(grammar)
  g = checked(grammar)
  json_stringify(
    {
      name: g[:name],
      infix: g[:infix],
      pipe: g[:pipe],
      unary: g[:unary],
      keywords: g[:reserved],
      lower: map(
        (r) -> [r[:name], r[:lower]],
        filter((r) -> r[:lower] != nil, g[:rules])
      )
    }
  )
end

@doc """
artifacts: Every artifact, by the file name it is written to.
"""
def artifacts(g)
  [
    ["grammar.js", () -> tree_sitter_js(g)],
    ["tree-sitter.json", () -> unlines([tree_sitter_json(g)])],
    ["highlights.scm", () -> highlights(g)],
    ["folds.scm", () -> folds(g)],
    ["indents.scm", () -> indents(g)],
    ["locals.scm", () -> locals(g)],
    ["injections.scm", () -> injections(g)],
    ["#{g[:name]}.kiwari.json", () -> unlines([spec_json(g)])],
    ["#{g[:name]}.lark", () -> lark(canonical(g))],
    ["#{g[:name]}.gbnf", () -> gbnf(canonical(g))]
  ]
end

@doc """
refused: Every spelling an operator row lists as an alias. blue reads each
one and a B-code refuses it (B0025 the symbols `&&`, `||` and `!`, B0031
the typographic ones), so the rows are the one list of refused spellings.

    refused({rules: []}) #=> []
    refused({infix: [{op: "or", aliases: ["||"]}], rules: []}) #=> ["||"]
"""
def refused(g)
  flat_map(
    concat_lists(as_set(g[:infix]), as_set(g[:unary])),
    (r) -> r[:aliases]
  )
end

@doc """
pruned: The expression with every literal in `gone` and every reference to
a rule in `dead` taken out, or nil when it is left matching nothing.

    pruned(choice([lit("&&"), lit("and")]), ["&&"], []) #=> choice([lit("and")])
    pruned(seq([lit("a"), lit("&&")]), ["&&"], []) #=> nil
    pruned(seq([lit("a"), opt(lit("&&"))]), ["&&"], []) #=> seq([lit("a")])
    pruned(ref("x"), [], ["x"]) #=> nil
"""
def pruned(e, gone, dead)
  k = e[:kind]
  if k == :lit
    if not member?(e[:text], gone)
      e
    end
  elsif k == :ref
    if not member?(e[:name], dead)
      e
    end
  elsif k == :pat
    e
  elsif k == :seq
    items = map((x) -> pruned(x, gone, dead), e[:items])
    if not member?(nil, items)
      seq(filter((x) -> x != seq([]), items))
    end
  elsif k == :choice
    items = filter(
      (x) -> not x.nil?,
      map((x) -> pruned(x, gone, dead), e[:items])
    )
    if not is_empty(items)
      choice(items)
    end
  else
    inner = pruned(e[:item], gone, dead)
    if not inner.nil?
      assoc(e, :item, inner)
    elsif k == :opt or k == :rep
      seq([])
    end
  end
end

@doc """
live_rules: The rules left once `pruned` takes every spelling in `gone` out of
them, run again while one more rule is left matching nothing; `dead` names
the rules already gone, and a reference to one goes too.

    live_rules([], ["&&"], []) #=> []
    map((r) -> r[:name], live_rules([rule("a", lit("&&"), nil), rule("b", ref("a"), nil), rule("c", lit("x"), nil)], ["&&"], [])) #=> ["c"]
"""
def live_rules(rules, gone, dead)
  bodies = map((r) -> assoc(r, :body, pruned(r[:body], gone, dead)), rules)
  now = map((r) -> r[:name], filter((r) -> r[:body].nil?, bodies))
  if size(now) == size(dead)
    filter((r) -> not r[:body].nil?, bodies)
  else
    live_rules(rules, gone, now)
  end
end

@doc """
canonical: The grammar with one spelling for each meaning: every spelling
`refused` names leaves the rules, a rule then left matching nothing leaves
with every reference to it, and the operator rows keep no aliases. kiwari's
own grammar still reads the aliases, so blue can name what it refuses; the
canonical grammar is the one a writer, or a model, is held to.

    canonical({rules: []})[:rules] #=> []
    member?("||", literals(canonical(blue))) #=> false
"""
def canonical(g)
  plain = (rows) -> map((r) -> assoc(r, :aliases, []), as_set(rows))
  kept = live_rules(as_set(g[:rules]), refused(g), [])
  assoc(
    assoc(assoc(g, :rules, kept), :infix, plain(g[:infix])),
    :unary,
    plain(g[:unary])
  )
end

@doc """
re_parse: A pattern in tree-sitter's dialect, as a tree each renderer reads:
`:alt` and `:cat` of items, `:group`, `:rep` with `min` and `max` (nil for
no bound), `:class` of ranges, and `:char`, a character as its `text` or
its code point in `hex`. A construct blue's grammar does not use is
refused, naming where it stands.

    re_parse("ab")[:items] #=> [{re: :char, text: "a"}, {re: :char, text: "b"}]
    re_parse("a|b")[:re] #=> :alt
    re_parse("x{0,2}")[:items] #=> [{re: :rep, item: {re: :char, text: "x"}, min: 0, max: 2}]
"""
def re_parse(source)
  cs = chars(source)
  r = re_alt(cs, 0)
  if r[1] != size(cs)
    raise(
      :kiwari_pattern,
      "kiwari reads no #{cs[r[1]]} at #{to_s(r[1])} of /#{source}/"
    )
  end
  first(r)
end

@doc """
re_alt: The alternation that starts at index `i` of the characters `cs`, and
the index past it: branches split at `|` make one `:alt`, and a single branch
is its own `:cat`.

    re_alt([], 0) #=> [{re: :cat, items: []}, 0]
    first(re_alt(chars("a|b"), 0))[:re] #=> :alt
    re_alt(chars("a|b"), 0)[1] #=> 3
"""
def re_alt(cs, i)
  r = re_cat(cs, i, [])
  if cs[r[1]] == "|"
    more = re_alt(cs, r[1] + 1)
    tail = first(more)
    items = if tail[:re] == :alt
      tail[:items]
    else
      [tail]
    end
    [{re: :alt, items: concat_lists([first(r)], items)}, more[1]]
  else
    r
  end
end

@doc """
re_cat: The atoms of one branch, each with its quantifier, from index `i` of
`cs` up to a `|`, a `)` or the end, after the items in `acc`, and the index
where the branch stops.

    re_cat([], 0, []) #=> [{re: :cat, items: []}, 0]
    re_cat(chars("ab|c"), 0, []) #=> [{re: :cat, items: [{re: :char, text: "a"}, {re: :char, text: "b"}]}, 2]
"""
def re_cat(cs, i, acc)
  c = cs[i]
  if c.nil? or c == "|" or c == ")"
    [{re: :cat, items: acc}, i]
  else
    a = re_atom(cs, i)
    q = re_quantified(cs, first(a), a[1])
    re_cat(cs, q[1], concat_lists(acc, [first(q)]))
  end
end

@doc """
re_hex: The pattern character whose code point is `h` in hex, written in
upper case.

    re_hex("1f") #=> {re: :char, hex: "1F"}
"""
def re_hex(h)
  {re: :char, hex: upcase(h)}
end

@doc """
re_rep: A pattern that repeats `item` at least `min` times and at most `max`,
where a nil `max` sets no bound.

    re_rep(re_hex("41"), 0, nil) #=> {re: :rep, item: {re: :char, hex: "41"}, min: 0, max: nil}
"""
def re_rep(item, min, max)
  {re: :rep, item:, min:, max:}
end

@doc """
re_find: The index of the first `c` at or after index `i` of `cs`. A pattern
that never closes is refused.

    re_find(chars("u{41}"), 1, "}") #=> 4
"""
def re_find(cs, i, c)
  at = position(c, drop(i, cs))
  if at < 0
    raise(:kiwari_pattern, "kiwari finds no #{c} closing #{join(cs, "")}")
  end
  i + at
end

@doc """
re_between: The text strictly between the indexes `open` and `close` of `cs`,
as the inside of `{0,2}` or `\\u{41}`.

    re_between(chars("{0,2}"), 0, 4) #=> "0,2"
    re_between(chars("{}"), 0, 1) #=> ""
"""
def re_between(cs, open, close)
  join(take(close - open - 1, drop(open + 1, cs)), "")
end

@doc """
re_atom: The one atom at index `i` of `cs`, and the index past it: a group
(`(?:` and `(` alike), a class, an escape, `.` as any character but a line
break, or the character itself.

    re_atom(chars("x"), 0) #=> [{re: :char, text: "x"}, 1]
    re_atom(chars("(?:a)"), 0) #=> [{re: :group, item: {re: :cat, items: [{re: :char, text: "a"}]}}, 5]
"""
def re_atom(cs, i)
  c = cs[i]
  if c == "("
    start = if cs[i + 1] == "?" and cs[i + 2] == ":"
      i + 3
    else
      i + 1
    end
    inner = re_alt(cs, start)
    if cs[inner[1]] != ")"
      raise(:kiwari_pattern, "kiwari finds no ) closing #{join(cs, "")}")
    end
    [{re: :group, item: first(inner)}, inner[1] + 1]
  elsif c == "["
    re_class(cs, i + 1)
  elsif c == "\\"
    re_escape(cs, i + 1)
  elsif c == "."
    [{re: :class, negated: true, ranges: [[re_hex("A"), re_hex("A")]]}, i + 1]
  else
    [{re: :char, text: c}, i + 1]
  end
end

@doc """
re_class: The character class whose body starts at index `i` of `cs`, just
past its `[`, negated when the body opens with `^`, and the index past its
`]`.

    re_class(chars("[^a]"), 1) #=> [{re: :class, negated: true, ranges: [[{re: :char, text: "a"}, {re: :char, text: "a"}]]}, 4]
"""
def re_class(cs, i)
  negated = cs[i] == "^"
  from = if negated
    i + 1
  else
    i
  end
  r = re_ranges(cs, from, [])
  [{re: :class, negated:, ranges: first(r)}, r[1]]
end

@doc """
re_ranges: The ranges of a class body from index `i` of `cs` to its `]`,
after those in `acc`, and the index past the `]`. Each range is a pair of
characters; a lone character is a range of one, and a named class adds its
own ranges.

    re_ranges(chars("]"), 0, []) #=> [[], 1]
    re_ranges(chars("a-c]"), 0, []) #=> [[[{re: :char, text: "a"}, {re: :char, text: "c"}]], 4]
"""
def re_ranges(cs, i, acc)
  c = cs[i]
  if c.nil?
    raise(:kiwari_pattern, "kiwari finds no ] closing #{join(cs, "")}")
  elsif c == "]"
    [acc, i + 1]
  elsif c == "\\" and member?(cs[i + 1], %w[p s d])
    p = re_escape(cs, i + 1)
    re_ranges(cs, p[1], concat_lists(acc, first(p)[:ranges]))
  else
    lo = re_class_char(cs, i)
    if cs[lo[1]] == "-" and cs[lo[1] + 1] != "]"
      hi = re_class_char(cs, lo[1] + 1)
      re_ranges(cs, hi[1], concat_lists(acc, [[first(lo), first(hi)]]))
    else
      re_ranges(cs, lo[1], concat_lists(acc, [[first(lo), first(lo)]]))
    end
  end
end

@doc """
re_class_char: The one character at index `i` of a class body, read through
its escape when it has one, and the index past it.

    re_class_char(chars("a"), 0) #=> [{re: :char, text: "a"}, 1]
    re_class_char(chars("\\n"), 0) #=> [{re: :char, hex: "A"}, 2]
"""
def re_class_char(cs, i)
  if cs[i] == "\\"
    re_escape(cs, i + 1)
  else
    [{re: :char, text: cs[i]}, i + 1]
  end
end

@doc """
unicode_classes: The character classes a pattern names, as code point ranges in hex:
`\\p{White_Space}`, `\\p{Cc}`, and `\\s` and `\\d` as tree-sitter reads them.

    map(first, unicode_classes) #=> ["White_Space", "Cc", "d"]
"""
def unicode_classes()
  [
    [
      "White_Space",
      [
        %w[9 D],
        %w[20 20],
        %w[85 85],
        %w[A0 A0],
        %w[1680 1680],
        %w[2000 200A],
        %w[2028 2029],
        %w[202F 202F],
        %w[205F 205F],
        %w[3000 3000]
      ]
    ],
    ["Cc", [%w[0 1F], %w[7F 9F]]],
    ["d", [%w[30 39]]]
  ]
end

@doc """
re_named: The class that a name in `unicode_classes` stands for. A name not
there is refused.

    re_named("d") #=> {re: :class, negated: false, ranges: [[{re: :char, hex: "30"}, {re: :char, hex: "39"}]]}
"""
def re_named(name)
  row = filter((p) -> first(p) == name, unicode_classes)
  if is_empty(row)
    raise(:kiwari_pattern, "kiwari knows no character class #{name}")
  end
  {
    re: :class,
    negated: false,
    ranges: map((r) -> [re_hex(first(r)), re_hex(r[1])], first(row)[1])
  }
end

@doc """
re_escape: The escape whose letter stands at index `i` of `cs`, just past its
backslash, and the index past it: a control (`\\n`, `\\t`, `\\r`), a code
point (`\\x41`, `\\u{41}`), a named class (`\\p{Cc}`, `\\s`, `\\d`), or the
character itself. A letter or digit kiwari does not know is refused.

    re_escape(chars("x41"), 0) #=> [{re: :char, hex: "41"}, 3]
    re_escape(chars("."), 0) #=> [{re: :char, text: "."}, 1]
"""
def re_escape(cs, i)
  c = cs[i]
  if c == "n"
    [re_hex("A"), i + 1]
  elsif c == "t"
    [re_hex("9"), i + 1]
  elsif c == "r"
    [re_hex("D"), i + 1]
  elsif c == "x"
    [re_hex(join([cs[i + 1], cs[i + 2]], "")), i + 3]
  elsif c == "u" and cs[i + 1] == "{"
    close = re_find(cs, i + 1, "}")
    [re_hex(re_between(cs, i + 1, close)), close + 1]
  elsif c == "p" and cs[i + 1] == "{"
    close = re_find(cs, i + 1, "}")
    [re_named(re_between(cs, i + 1, close)), close + 1]
  elsif c == "s"
    [re_named("White_Space"), i + 1]
  elsif c == "d"
    [re_named("d"), i + 1]
  elsif c.nil? or
      contains?("abcefghijklmoqvwyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", c)
    raise(:kiwari_pattern, "kiwari reads no escape \\#{c} in #{join(cs, "")}")
  else
    [{re: :char, text: c}, i + 1]
  end
end

@doc """
re_quantified: The atom with the quantifier at index `i` of `cs` put on it
(`*`, `+`, `?`, `{m}`, `{m,}` or `{m,n}`), and the index past it. With no
quantifier there, the atom stays as it is.

    re_quantified([], re_hex("41"), 0) #=> [{re: :char, hex: "41"}, 0]
    re_quantified(chars("a+"), {re: :char, text: "a"}, 1) #=> [{re: :rep, item: {re: :char, text: "a"}, min: 1, max: nil}, 2]
"""
def re_quantified(cs, atom, i)
  c = cs[i]
  if c == "*"
    [re_rep(atom, 0, nil), i + 1]
  elsif c == "+"
    [re_rep(atom, 1, nil), i + 1]
  elsif c == "?"
    [re_rep(atom, 0, 1), i + 1]
  elsif c == "{" and contains?("0123456789", to_s(cs[i + 1]))
    close = re_find(cs, i, "}")
    bounds = split(re_between(cs, i, close), ",")
    lo = to_int!(first(bounds))
    hi = if size(bounds) == 1
      lo
    elsif bounds[1] == ""
      nil
    else
      to_int!(bounds[1])
    end
    [re_rep(atom, lo, hi), close + 1]
  else
    [atom, i]
  end
end

@doc """
re_bounds: The quantifier that writes a repetition's bounds: `*`, `+` and `?`
where one fits, else `{m}`, `{m,}` or `{m,n}`.

    re_bounds(re_rep(re_hex("41"), 0, nil)) #=> "*"
    re_bounds(re_rep(re_hex("41"), 2, 3)) #=> "{2,3}"
"""
def re_bounds(t)
  lo = t[:min]
  hi = t[:max]
  if lo == 0 and hi.nil?
    "*"
  elsif lo == 1 and hi.nil?
    "+"
  elsif lo == 0 and hi == 1
    "?"
  elsif hi.nil?
    "{#{to_s(lo)},}"
  elsif lo == hi
    "{#{to_s(lo)}}"
  else
    "{#{to_s(lo)},#{to_s(hi)}}"
  end
end

@doc """
hex8: A code point in hex as the eight-digit `\\U` escape that Python's `re`
and GBNF both read.

    hex8("1F") #=> "\\U0000001F"
"""
def hex8(h)
  "\\U#{join(repeatedly(() -> "0", 8 - length(h)), "")}#{h}"
end

@doc """
controls: The control characters a literal writes as an escape, each paired
with its escape: a line break, a tab and a carriage return.

    size(controls) #=> 3
    first(controls)[1] #=> "\\n"
"""
def controls()
  [[line_break, "\\n"], ["\t", "\\t"], ["\r", "\\r"]]
end

@doc """
control_escape: The escape that a control character is written as, or nil
for any other text.

    control_escape("\t") #=> "\\t"
    control_escape("a") #=> nil
"""
def control_escape(text)
  row = filter((c) -> first(c) == text, controls)
  if not is_empty(row)
    first(row)[1]
  end
end

@doc """
py_char: A pattern character as Python's `re` reads it inside a Lark literal. A quote is
written by its code, since Lark reads a backslash before one as an escape
of the quote alone.

    py_char({re: :char, text: "\""}, "") #=> "\\x22"
"""
def py_char(c, specials)
  t = c[:text]
  if t.nil?
    hex8(c[:hex])
  elsif t == "\""
    "\\x22"
  elsif not control_escape(t).nil?
    control_escape(t)
  elsif contains?(specials, t)
    "\\#{t}"
  else
    t
  end
end

@doc """
char_range: One character-class range written by `char`, the target's escape
for one character: a single character when both ends agree, `lo-hi` otherwise.

    char_range(["a", "c"], (c) -> c) #=> "a-c"
    char_range(["x", "x"], (c) -> c) #=> "x"
"""
def char_range(r, char)
  lo = char(first(r))
  if first(r) == r[1]
    lo
  else
    "#{lo}-#{char(r[1])}"
  end
end

@doc """
py_re: A pattern tree as Python's `re` reads it, `/` escaped for a Lark literal.

    py_re(re_parse("a|b")) #=> "(?:a|b)"
"""
def py_re(t)
  k = t[:re]
  if k == :alt
    "(?:#{join(map(py_re, t[:items]), "|")})"
  elsif k == :cat
    join(map(py_re, t[:items]), "")
  elsif k == :group
    "(?:#{py_re(t[:item])})"
  elsif k == :rep
    "(?:#{py_re(t[:item])})#{re_bounds(t)}"
  elsif k == :class
    negation = if t[:negated]
      "^"
    else
      ""
    end
    "[#{negation}#{join(map((r) -> char_range(r, (c) -> py_char(c, "\\]^-[/")), t[:ranges]), "")}]"
  else
    py_char(t, "\\.^$|?*+()[]{}/")
  end
end

@doc """
gbnf_char: A pattern character as GBNF writes it: a code point as `\\U`, a
control as its escape, and a character GBNF reads as syntax by its `\\x`
code. A backslash or a quote is syntax anywhere; `[`, `]`, `-` and `^` are
syntax only inside a class (`in_class`).

    gbnf_char({re: :char, text: "-"}, true) #=> "\\x2D"
    gbnf_char({re: :char, text: "-"}, false) #=> "-"
"""
def gbnf_char(c, in_class)
  t = c[:text]
  specials = [
    ["\\", "5C"],
    ["\"", "22"],
    ["]", "5D"],
    ["[", "5B"],
    %w[- 2D],
    %w[^ 5E]
  ]
  row = filter((s) -> first(s) == t, specials)
  if t.nil?
    hex8(c[:hex])
  elsif not control_escape(t).nil?
    control_escape(t)
  elsif not is_empty(row) and (in_class or member?(t, ["\\", "\""]))
    "\\x#{first(row)[1]}"
  else
    t
  end
end

@doc """
gbnf_re: A pattern tree as GBNF, the grammar format llama.cpp reads.

    gbnf_re(re_parse("[a-c]+")) #=> "([a-c])+"
"""
def gbnf_re(t)
  k = t[:re]
  if k == :alt
    "(#{join(map(gbnf_re, t[:items]), " | ")})"
  elsif k == :cat
    if is_empty(t[:items])
      "\"\""
    else
      join(map(gbnf_re, t[:items]), " ")
    end
  elsif k == :group
    "(#{gbnf_re(t[:item])})"
  elsif k == :rep
    "(#{gbnf_re(t[:item])})#{re_bounds(t)}"
  elsif k == :class
    negation = if t[:negated]
      "^"
    else
      ""
    end
    "[#{negation}#{join(map((r) -> char_range(r, (c) -> gbnf_char(c, true)), t[:ranges]), "")}]"
  else
    "\"#{gbnf_char(t, false)}\""
  end
end

@doc """
token_re: A token's expression as one pattern tree: its literals as characters, its
patterns parsed. A token names no rule, so a reference in one is refused.

    py_re(token_re(seq([lit("#"), pat("[a-z]*")]))) #=> "#(?:[a-z])*"
"""
def token_re(e)
  k = e[:kind]
  if k == :lit
    {re: :cat, items: map((c) -> {re: :char, text: c}, chars(e[:text]))}
  elsif k == :pat
    re_parse(e[:source])
  elsif k == :seq
    {re: :cat, items: map(token_re, e[:items])}
  elsif k == :choice
    {re: :alt, items: map(token_re, e[:items])}
  elsif k == :rep
    re_rep(token_re(e[:item]), 0, nil)
  elsif k == :rep1
    re_rep(token_re(e[:item]), 1, nil)
  elsif k == :opt
    re_rep(token_re(e[:item]), 0, 1)
  elsif k == :ref
    raise(
      :kiwari_token,
      "a token holds no rule, and this one names #{e[:name]}"
    )
  else
    token_re(e[:item])
  end
end

@doc """
text_literal: A literal's text as a quoted string, with its backslashes,
quotes and control characters escaped, as Lark and GBNF both read it.

    text_literal("") #=> "\"\""
    text_literal("a\"b") #=> "\"a\\\"b\""
"""
def text_literal(text)
  escaped = replace(replace(text, "\\", "\\\\"), "\"", "\\\"")
  "\"#{reduce((s, c) -> replace(s, first(c), c[1]), escaped, controls)}\""
end

@doc """
lexical?: Whether a rule is a token: its body, under any precedence, is a pattern or a
token, so Lark reads it as a terminal.

    lexical?(rule("n", token(pat("[0-9]+")), nil)) #=> true
    lexical?(rule("e", seq([]), nil)) #=> false
"""
def lexical?(r)
  member?(bare(r[:body])[:kind], %i[token immediate pat])
end

@doc """
lark_item: An expression as Lark writes it inside a rule: a literal quoted,
a pattern or token as `/…/`, a reference to a token rule (one of
`lexicals`) in upper case, and each combinator as its operator.

    lark_item(seq([ref("num"), opt(lit("+"))]), ["num"]) #=> "NUM (\"+\")?"
    lark_item(seq([]), []) #=> ""
"""
def lark_item(e, lexicals)
  k = e[:kind]
  each = (xs) -> map((x) -> lark_item(x, lexicals), xs)
  if k == :lit
    text_literal(e[:text])
  elsif k == :pat or k == :token or k == :immediate
    "/#{py_re(token_re(e))}/"
  elsif k == :ref
    if member?(e[:name], lexicals)
      upcase(e[:name])
    else
      e[:name]
    end
  elsif k == :seq
    join(each(e[:items]), " ")
  elsif k == :choice
    "(#{join(each(e[:items]), " | ")})"
  elsif k == :rep
    "(#{lark_item(e[:item], lexicals)})*"
  elsif k == :rep1
    "(#{lark_item(e[:item], lexicals)})+"
  elsif k == :opt
    "(#{lark_item(e[:item], lexicals)})?"
  else
    lark_item(e[:item], lexicals)
  end
end

@doc """
lark_ignore: The `%ignore` line for one extra. Lark ignores a pattern or a
token rule, so any other extra is refused.

    lark_ignore(ref("comment"), ["comment"]) #=> "%ignore COMMENT"
    lark_ignore(pat("x"), []) #=> "%ignore /x/"
"""
def lark_ignore(e, lexicals)
  if e[:kind] == :pat
    "%ignore /#{py_re(re_parse(e[:source]))}/"
  elsif e[:kind] == :ref and member?(e[:name], lexicals)
    "%ignore #{upcase(e[:name])}"
  else
    raise(
      :kiwari_extra,
      "Lark ignores a pattern or a token rule, not #{to_s(e)}"
    )
  end
end

@doc """
lark: The grammar as Lark reads it, for an Earley parser: each token rule a
terminal, every other rule a rule, the extras ignored, and the first rule
the start. Precedence and conflicts are tree-sitter's way to pick one tree;
an Earley parser keeps every tree, so neither is written. An empty spec is
an empty grammar.

    lark({rules: []}) #=> ""
"""
def lark(g)
  rules = as_set(g[:rules])
  if is_empty(rules)
    ""
  else
    lexicals = map((r) -> r[:name], filter(lexical?, rules))
    line = fn(r)
      if member?(r[:name], lexicals)
        "#{upcase(r[:name])}: /#{py_re(token_re(r[:body]))}/"
      else
        "#{r[:name]}: #{lark_item(r[:body], lexicals)}"
      end
    end
    unlines(
      concat_lists(
        [generated_by("//"), "start: #{first(rules)[:name]}"],
        concat_lists(
          map(line, rules),
          map((e) -> lark_ignore(e, lexicals), as_set(g[:extras]))
        )
      )
    )
  end
end

@doc """
unwrapped: The expression under every field, alias and precedence that wraps
it, since none of them changes what text it matches.

    unwrapped(field("f", alias(lit("a"), "b"))) #=> lit("a")
    unwrapped(seq([])) #=> seq([])
"""
def unwrapped(e)
  if member?(e[:kind], %i[field alias prec])
    unwrapped(e[:item])
  else
    e
  end
end

@doc """
items_of: The items of one alternative in order, with each nested sequence
flattened and each wrapper taken off.

    items_of(seq([])) #=> []
    items_of(seq([lit("a"), field("f", seq([ref("b"), lit("c")]))])) #=> [lit("a"), ref("b"), lit("c")]
"""
def items_of(e)
  b = unwrapped(e)
  if b[:kind] == :seq
    flat_map(b[:items], items_of)
  else
    [b]
  end
end

@doc """
alts_of: A rule's body as its alternatives, each a list of items, with every field,
alias and precedence above them taken off.

    alts_of(choice([lit("a"), seq([ref("b"), field("f", lit("c"))])])) #=> [[lit("a")], [ref("b"), lit("c")]]
"""
def alts_of(e)
  b = unwrapped(e)
  if b[:kind] == :choice
    flat_map(b[:items], alts_of)
  else
    [items_of(b)]
  end
end

@doc """
nullable?: Whether an expression can match no text, where `nulls` names the
rules already known to.

    nullable?(seq([]), []) #=> true
    nullable?(lit("a"), []) #=> false
    nullable?(seq([opt(lit("a")), ref("b")]), ["b"]) #=> true
"""
def nullable?(e, nulls)
  k = e[:kind]
  if member?(k, %i[lit pat token immediate])
    false
  elsif k == :ref
    member?(e[:name], nulls)
  elsif k == :seq
    every?((x) -> nullable?(x, nulls), e[:items])
  elsif k == :choice
    any?((x) -> nullable?(x, nulls), e[:items])
  elsif k == :opt or k == :rep
    true
  else
    nullable?(e[:item], nulls)
  end
end

@doc """
nullable_rules: The names of the rules in `table` that can match no text,
grown from `nulls` until no more join: a rule joins when one of its
alternatives holds only items that can.

    nullable_rules([], []) #=> []
    nullable_rules([{name: "a", alts: [[]]}, {name: "b", alts: [[ref("a")]]}, {name: "c", alts: [[lit("x")]]}], []) #=> ["a", "b"]
"""
def nullable_rules(table, nulls)
  now = map(
    (r) -> r[:name],
    filter(
      (r) -> any?((alt) -> every?((x) -> nullable?(x, nulls), alt), r[:alts]),
      table
    )
  )
  if size(now) == size(nulls)
    now
  else
    nullable_rules(table, now)
  end
end

@doc """
left_refs: The rules an expression can begin with, looking past each leading
part that can match no text (`nulls` names the rules that can).

    left_refs(lit("x"), []) #=> []
    left_refs(seq([opt(lit("x")), ref("a")]), []) #=> ["a"]
"""
def left_refs(e, nulls)
  k = e[:kind]
  if k == :ref
    [e[:name]]
  elsif k == :seq
    leading_refs(e[:items], nulls)
  elsif k == :choice
    flat_map(e[:items], (x) -> left_refs(x, nulls))
  elsif member?(k, %i[lit pat token immediate])
    []
  else
    left_refs(e[:item], nulls)
  end
end

@doc """
leading_refs: The rules a run of items can begin with: those its first item
begins with, and the next item's too while every item before can match no
text.

    leading_refs([], []) #=> []
    leading_refs([ref("a"), ref("b")], ["a"]) #=> ["a", "b"]
    leading_refs([ref("a"), ref("b")], []) #=> ["a"]
"""
def leading_refs(items, nulls)
  if is_empty(items)
    []
  elsif nullable?(first(items), nulls)
    concat_lists(
      left_refs(first(items), nulls),
      leading_refs(retsu::rest(items), nulls)
    )
  else
    left_refs(first(items), nulls)
  end
end

@doc """
left_edges: Each rule's name mapped to the rules it can begin with, the
graph in which a cycle is left recursion.

    left_edges([]) #=> {}
    get(left_edges([{name: "e", alts: [[ref("e"), lit("+")], [lit("1")]]}]), "e") #=> ["e"]
"""
def left_edges(table)
  nulls = nullable_rules(table, [])
  reduce(
    fn(m, r)
      assoc(
        m,
        r[:name],
        distinct(flat_map(r[:alts], (alt) -> leading_refs(alt, nulls)))
      )
    end,
    {},
    table
  )
end

@doc """
left_reach: Every rule that `frontier` reaches through the `edges` of
`left_edges`, added to the rules in `seen`.

    left_reach({}, [], []) #=> []
    left_reach(left_edges([{name: "a", alts: [[ref("b")]]}, {name: "b", alts: [[ref("a")]]}]), ["a"], []) #=> ["a", "b"]
"""
def left_reach(edges, frontier, seen)
  fresh = filter((n) -> not member?(n, seen), frontier)
  if is_empty(fresh)
    seen
  else
    left_reach(
      edges,
      distinct(flat_map(fresh, (n) -> as_set(get(edges, n)))),
      concat_lists(seen, fresh)
    )
  end
end

@doc """
left_recursive: The rules that can begin with themselves, past any part that can match
nothing.

    left_recursive([{name: "e", alts: [[ref("e"), lit("+")], [lit("1")]]}]) #=> ["e"]
    left_recursive([{name: "e", alts: [[lit("1"), ref("e")]]}]) #=> []
"""
def left_recursive(table)
  edges = left_edges(table)
  map(
    (r) -> r[:name],
    filter(
      fn(r)
        member?(r[:name], left_reach(edges, as_set(get(edges, r[:name])), []))
      end,
      table
    )
  )
end

@doc """
opens_with?: Whether an alternative's first item is a reference to the rule
`name`.

    opens_with?([], "e") #=> false
    opens_with?([ref("e"), lit("+")], "e") #=> true
"""
def opens_with?(alt, name)
  not is_empty(alt) and first(alt)[:kind] == :ref and first(alt)[:name] == name
end

@doc """
alts_named: The alternatives of the rule `name` in `table`.

    alts_named([{name: "e", alts: [[lit("1")]]}], "e") #=> [[lit("1")]]
"""
def alts_named(table, name)
  first(filter((r) -> r[:name] == name, table))[:alts]
end

@doc """
replaced: The table with the rule `name` replaced, in its place, by the
`rules` listed.

    replaced([{name: "a", alts: []}, {name: "b", alts: []}], "a", []) #=> [{name: "b", alts: []}]
"""
def replaced(table, name, rules)
  flat_map(
    table,
    fn(r)
      if r[:name] == name
        rules
      else
        [r]
      end
    end
  )
end

@doc """
trimmed: The steps of a loop, each step's trailing optional part dropped when that part
is a step alone: the loop can take it as its next step, so the option only
gives the same text a second parse.

    trimmed([[lit("."), opt(ref("args"))], [ref("args")]]) #=> [[lit(".")], [ref("args")]]
    trimmed([[lit("."), opt(ref("args"))]]) #=> [[lit("."), opt(ref("args"))]]
"""
def trimmed(steps)
  map(
    fn(s)
      if not is_empty(s) and
          last(s)[:kind] == :opt and
          member?([unwrapped(last(s)[:item])], steps)
        butlast(s)
      else
        s
      end
    end,
    steps
  )
end

@doc """
without_left_recursion: The rule with its alternatives `alts`, a loop `A → A γ | β` turned into
`A → β A_tail` and `A_tail → γ A_tail | ε`. A step that ends in the rule
itself (`A → A op A`) ends instead in `A_head`, the alternatives β, since a
second `A_tail` there only gives the same text a second parse.

    without_left_recursion([{name: "e", alts: []}], "e", [[ref("e"), lit("+"), ref("e")], [lit("1")]]) #=> [{name: "e", alts: [[ref("e_head"), ref("e_tail")]]}, {name: "e_head", alts: [[lit("1")]]}, {name: "e_tail", alts: [[], [lit("+"), ref("e_head"), ref("e_tail")]]}]
"""
def without_left_recursion(table, name, alts)
  looping = filter((alt) -> opens_with?(alt, name), alts)
  if is_empty(looping)
    replaced(table, name, [{name:, alts:}])
  else
    tail = ref("#{name}_tail")
    start = ref("#{name}_head")
    base = filter((alt) -> not opens_with?(alt, name), alts)
    bodies = map(retsu::rest, looping)
    closes = (b) -> not is_empty(b) and last(b) == ref(name)
    steps = trimmed(
      map(
        fn(b)
          if closes(b)
            concat_lists(butlast(b), [start])
          else
            b
          end
        end,
        bodies
      )
    )
    after = {
      name: tail[:name],
      alts: concat_lists([[]], map((s) -> concat_lists(s, [tail]), steps))
    }
    if any?(closes, bodies)
      replaced(
        table,
        name,
        [
          {name:, alts: [[start, tail]]},
          {name: start[:name], alts: base},
          after
        ]
      )
    else
      replaced(
        table,
        name,
        [{name:, alts: map((alt) -> concat_lists(alt, [tail]), base)}, after]
      )
    end
  end
end

@doc """
paull: The table after Paull's substitution over the rules in `order`: an
alternative that opens with a rule in `done` takes that rule's
alternatives in its place, and then the rule's own loop becomes a tail
(`without_left_recursion`).

    paull([], [], []) #=> []
    paull([{name: "e", alts: [[ref("e"), lit("+")], [lit("1")]]}], ["e"], []) #=> [{name: "e", alts: [[lit("1"), ref("e_tail")]]}, {name: "e_tail", alts: [[], [lit("+"), ref("e_tail")]]}]
"""
def paull(table, order, done)
  if is_empty(order)
    table
  else
    name = first(order)
    alts = reduce(
      fn(acc, j)
        flat_map(
          acc,
          fn(alt)
            if opens_with?(alt, j)
              map(
                (b) -> concat_lists(b, retsu::rest(alt)),
                alts_named(table, j)
              )
            else
              [alt]
            end
          end
        )
      end,
      alts_named(table, name),
      done
    )
    paull(
      without_left_recursion(table, name, alts),
      retsu::rest(order),
      concat_lists(done, [name])
    )
  end
end

@doc """
left_free: The rules with no left recursion, for a reader that cannot follow
it: Paull's substitution over the rules that loop, the rule each other one
opens with taken last, then each loop turned into a tail. A loop the
substitution cannot reach is refused, naming its rules.

    left_free([{name: "e", alts: [[ref("e"), lit("+")], [lit("1")]]}]) #=> [{name: "e", alts: [[lit("1"), ref("e_tail")]]}, {name: "e_tail", alts: [[], [lit("+"), ref("e_tail")]]}]
"""
def left_free(table)
  loops = left_recursive(table)
  edges = left_edges(table)
  opened = (n) -> size(filter((m) -> member?(n, as_set(get(edges, m))), loops))
  done = paull(table, sort_keyed(opened, loops), [])
  left = left_recursive(done)
  if not is_empty(left)
    raise(
      :kiwari_left_recursion,
      "GBNF reads no left recursion, and these rules still have it: #{join(left, ", ")}"
    )
  end
  done
end

@doc """
gbnf_name: A rule's name as GBNF reads it, which takes no `_`: each `_` is a
`-`, and a hidden rule's leading `_` reads `hidden-`.

    gbnf_name("source_file") #=> "source-file"
    gbnf_name("_top_statement") #=> "hidden-top-statement"
"""
def gbnf_name(name)
  if starts_with?(name, "_")
    "hidden#{replace(name, "_", "-")}"
  else
    replace(name, "_", "-")
  end
end

@doc """
spaced: An item with `ws` before it, unless it stands inside a token
(`lexical`), where nothing may come between its characters.

    spaced("\"x\"", false) #=> "ws \"x\""
    spaced("\"x\"", true) #=> "\"x\""
"""
def spaced(s, lexical)
  if lexical
    s
  else
    "ws #{s}"
  end
end

@doc """
gbnf_item: An item as GBNF. Outside a token each literal, pattern and token is
preceded by `ws`, the extras tree-sitter lets stand between tokens; inside
a token, and before an immediate one, nothing is.

    gbnf_item(seq([ref("_x"), immediate(ref("y"))]), false) #=> "hidden-x (y)"
"""
def gbnf_item(e, lexical)
  k = e[:kind]
  each = (xs) -> map((x) -> gbnf_item(x, lexical), xs)
  if k == :lit
    spaced(text_literal(e[:text]), lexical)
  elsif k == :pat
    spaced("(#{gbnf_re(re_parse(e[:source]))})", lexical)
  elsif k == :ref
    gbnf_name(e[:name])
  elsif k == :token
    spaced("(#{gbnf_item(e[:item], true)})", lexical)
  elsif k == :immediate
    "(#{gbnf_item(e[:item], true)})"
  elsif k == :seq
    if is_empty(e[:items])
      "\"\""
    else
      join(each(e[:items]), " ")
    end
  elsif k == :choice
    "(#{join(each(e[:items]), " | ")})"
  elsif k == :rep
    "(#{gbnf_item(e[:item], lexical)})*"
  elsif k == :rep1
    "(#{gbnf_item(e[:item], lexical)})+"
  elsif k == :opt
    "(#{gbnf_item(e[:item], lexical)})?"
  else
    gbnf_item(e[:item], lexical)
  end
end

@doc """
gbnf_extra: One extra as GBNF, inside a token: an extra that names a rule is
written as that rule's body.

    gbnf_extra({rules: []}, lit("x")) #=> "\"x\""
    gbnf_extra({rules: [rule("c", lit("#"), nil)]}, ref("c")) #=> "\"#\""
"""
def gbnf_extra(g, e)
  if e[:kind] == :ref
    gbnf_item(
      first(filter((r) -> r[:name] == e[:name], g[:rules]))[:body],
      true
    )
  else
    gbnf_item(e, true)
  end
end

@doc """
gbnf_alt: One alternative's items as GBNF, outside a token, joined by spaces.

    gbnf_alt([]) #=> ""
    gbnf_alt([lit("a"), ref("b_c")]) #=> "ws \"a\" b-c"
"""
def gbnf_alt(alt)
  join(map((x) -> gbnf_item(x, false), alt), " ")
end

@doc """
reserved_words: The words a grammar reserves, its surface and block words
together, each once; none when it reserves nothing.

    reserved_words({}) #=> []
    reserved_words({reserved: {surface: ["if", "end"], block: ["end"]}}) #=> ["if", "end"]
"""
def reserved_words(g)
  r = g[:reserved]
  if r.nil?
    []
  else
    distinct(concat_lists(as_set(r[:surface]), as_set(r[:block])))
  end
end

@doc """
code_point: A pattern character's code point.

    code_point({re: :char, hex: "1F"}) #=> 31
    code_point({re: :char, text: "a"}) #=> 97
    code_point({re: :char, text: "≡"}) #=> 8801
"""
def code_point(c)
  if c[:text].nil?
    reduce(
      (n, d) -> n * 16 + position(d, chars("0123456789ABCDEF")),
      0,
      chars(c[:hex])
    )
  else
    bs = text_bytes(c[:text])
    lead = first(bs) % [0, 128, 32, 16, 8][size(bs)]
    reduce((n, b) -> n * 64 + b % 64, lead, retsu::rest(bs))
  end
end

@doc """
point_char: The pattern character of a code point.

    point_char(255) #=> {re: :char, hex: "FF"}
    point_char(0) #=> {re: :char, hex: "0"}
"""
def point_char(n)
  digit = chars("0123456789ABCDEF")[n % 16]
  if n < 16
    re_hex(digit)
  else
    re_hex("#{point_char(truncate(n / 16))[:hex]}#{digit}")
  end
end

@doc """
range_without: The code points `lo` to `hi` as the ranges left once the
sorted `points` are taken out; an empty range is no range.

    range_without(1, 0, []) #=> []
    range_without(97, 99, [98]) #=> [[point_char(97), point_char(97)], [point_char(99), point_char(99)]]
"""
def range_without(lo, hi, points)
  inside = filter((p) -> p >= lo and p <= hi, points)
  if lo > hi
    []
  elsif is_empty(inside)
    [[point_char(lo), point_char(hi)]]
  else
    p = first(inside)
    concat_lists(
      range_without(lo, p - 1, []),
      range_without(p + 1, hi, retsu::rest(inside))
    )
  end
end

@doc """
without_points: A one-character pattern that no longer matches the code points listed.

    py_re(without_points(re_parse("[a-c]"), [98])) #=> "[\\U00000061\\U00000063]"
"""
def without_points(t, points)
  k = t[:re]
  if k == :class and t[:negated]
    assoc(
      t,
      :ranges,
      concat_lists(
        t[:ranges],
        map((p) -> [point_char(p), point_char(p)], points)
      )
    )
  elsif k == :class
    sorted = sort_keyed((p) -> p, points)
    assoc(
      t,
      :ranges,
      flat_map(
        t[:ranges],
        (r) -> range_without(code_point(first(r)), code_point(r[1]), sorted)
      )
    )
  elsif k == :group
    assoc(t, :item, without_points(t[:item], points))
  elsif k == :cat and size(t[:items]) == 1
    without_points(first(t[:items]), points)
  elsif k == :alt
    assoc(t, :items, map((x) -> without_points(x, points), t[:items]))
  else
    raise(
      :kiwari_word,
      "kiwari takes characters out of a class, not #{to_s(t)}"
    )
  end
end

@doc """
word_parts: A word pattern as its first character, the character it repeats after, and
what may close it: the shape `first more* after` of an identifier.

    word_parts(re_parse("ab*")) #=> {start: {re: :char, text: "a"}, more: {re: :char, text: "b"}, after: []}
"""
def word_parts(tree)
  items = if tree[:re] == :cat
    tree[:items]
  else
    [tree]
  end
  again = items[1]
  if again.nil? or
      again[:re] != :rep or
      again[:min] != 0 or
      not again[:max].nil?
    raise(
      :kiwari_word,
      "a word pattern is a first character, a repeated one and a close"
    )
  end
  {start: first(items), more: again[:item], after: drop(2, items)}
end

@doc """
word_node: A word that is none of `words`, from the `prefix` read so far, as GBNF: each
character that keeps it on a word's path follows the path, any other
leaves it, and it may end only where no word ends, or past a closing
character there.

    starts_with?(word_node(word_parts(re_parse("[a-z][a-z]*")), ["if"], ""), "(\"i\" (\"f\" (") #=> true
"""
def word_node(parts, words, prefix)
  n = length(prefix)
  kids = distinct(
    map(
      (w) -> chars(w)[n],
      filter((w) -> starts_with?(w, prefix) and length(w) > n, words)
    )
  )
  close = {re: :cat, items: parts[:after]}
  free = "#{gbnf_re(re_rep(parts[:more], 0, nil))} #{gbnf_re(close)}"
  from = if prefix == ""
    parts[:start]
  else
    parts[:more]
  end
  leave = "#{gbnf_re(without_points(from, map((c) -> code_point({re: :char, text: c}), kids)))} #{free}"
  steps = map(
    (c) -> "#{text_literal(c)} #{word_node(parts, words, "#{prefix}#{c}")}",
    kids
  )
  ends = if prefix == ""
    []
  elsif not member?(prefix, words)
    [gbnf_re(close)]
  elsif size(parts[:after]) == 1 and first(parts[:after])[:re] == :rep
    [gbnf_re(first(parts[:after])[:item])]
  else
    []
  end
  "(#{join(concat_lists(concat_lists(steps, [leave]), ends), " | ")})"
end

@doc """
gbnf: The grammar as GBNF, which llama.cpp and llguidance read to hold a
model's output to it: `root` the first rule and the extras after it, `ws`
the extras, and the rules without left recursion (`left_free`), which
GBNF refuses. An empty spec is an empty grammar.

    gbnf({rules: []}) #=> ""
"""
def gbnf(g)
  rules = as_set(g[:rules])
  if is_empty(rules)
    ""
  else
    table = left_free(
      map((r) -> {name: r[:name], alts: alts_of(r[:body])}, rules)
    )
    names = concat_lists(%w[root ws], map((r) -> gbnf_name(r[:name]), table))
    if distinct(names) != names
      raise(
        :kiwari_gbnf,
        "two rules have one GBNF name among #{join(names, " ")}"
      )
    end
    extras = map((e) -> gbnf_extra(g, e), as_set(g[:extras]))
    words = reserved_words(g)
    line = fn(r)
      if r[:name] == g[:word] and not is_empty(words)
        body = first(filter((x) -> x[:name] == r[:name], rules))[:body]
        "#{gbnf_name(r[:name])} ::= ws #{word_node(word_parts(token_re(body)), words, "")}"
      else
        "#{gbnf_name(r[:name])} ::= #{join(map(gbnf_alt, sort_keyed((alt) -> size(take(1, alt)), r[:alts])), " | ")}"
      end
    end
    unlines(
      concat_lists(
        [
          generated_by("#"),
          "root ::= #{gbnf_name(first(rules)[:name])} ws",
          "ws ::= (#{join(extras, " | ")})*"
        ],
        map(line, table)
      )
    )
  end
end

@doc """
render: The artifact a file named `file` holds, or a refusal naming the ones there are.
"""
def render(g, file)
  row = filter((a) -> first(a) == file, artifacts(g))
  if is_empty(row)
    raise(
      :kiwari_artifact,
      "kiwari renders #{join(map((a) -> first(a), artifacts(g)), ", ")}, not #{file}"
    )
  end
  first(row)[1]()
end

# ── blue ───────────────────────────────────────────────────────────────────
#
# blue's surface as blue-lang-syntax parses it (lex.rs, parse.rs). Where a
# rule is shaped by a decision of that parser, the note says which one.

def nl()
  rep(ref("_newline"))
end

def comma_sep(item)
  opt(seq([item, nl, rep(seq([lit(","), nl, item, nl]))]))
end

def map_entry()
  choice([ref("pair"), ref("pun_pair"), ref("rocket_pair")])
end

def positional()
  choice([ref("_expression"), ref("splat")])
end

@doc """
lines: Statements, one per line; the first may share the header's line
(`fn(x) x * 2 end`), and the block may end on a statement's own line.
"""
def lines(stmt)
  choice([seq([rep1(seq([stmt, rep1(ref("_newline"))])), opt(stmt)]), stmt])
end

def block(stmt)
  choice([seq([rep1(ref("_newline")), opt(lines(stmt))]), lines(stmt)])
end

@doc """
ident_pattern: An identifier: an ASCII letter or `_`, or any character outside ASCII that
is not an operator alias, whitespace or a control character (kigou), then
letters, digits, `_` or anything outside ASCII, then one `?` or `!`.
"""
def ident_pattern(aliases)
  "(?:[A-Za-z_]|[^\\x00-\\x7F\\p{White_Space}\\p{Cc}#{join(aliases, "")}])[A-Za-z0-9_\\u{80}-\\u{10FFFF}]*[?!]?"
end

def infix_rows()
  [
    {op: "or", aliases: %w[|| ∨], power: [1, 2], callee: "or"},
    {op: "and", aliases: %w[&& ∧], power: [3, 4], callee: "and"},
    {op: "==", aliases: ["≡"], power: [5, 6], callee: "equal?"},
    {op: "!=", aliases: ["≠"], power: [5, 6], callee: "not="},
    {op: "<", aliases: [], power: [5, 6], callee: "<"},
    {op: "<=", aliases: ["≤"], power: [5, 6], callee: "<="},
    {op: ">", aliases: [], power: [5, 6], callee: ">"},
    {op: ">=", aliases: ["≥"], power: [5, 6], callee: ">="},
    {op: "+", aliases: [], power: [7, 8], callee: "+"},
    {op: "-", aliases: ["−"], power: [7, 8], callee: "-"},
    {op: "*", aliases: ["×"], power: [9, 10], callee: "*"},
    {op: "/", aliases: ["÷"], power: [9, 10], callee: "/"},
    {op: "%", aliases: [], power: [9, 10], callee: "mod"}
  ]
end

@doc """
unary_rows: A prefix operator's operand is parsed at power 11 (`expr(11)`): above every
infix row, so it is a postfix chain, never a binary.
"""
def unary_rows()
  [
    {op: "-", aliases: ["−"], power: 11, head: ["seq", %w[sym -], ["int", 0]]},
    {op: "not", aliases: %w[! ¬], power: 11, head: %w[sym not]}
  ]
end

def spellings(row)
  concat_lists([row[:op]], row[:aliases])
end

@doc """
binary_rule: One binary rule per binding power, left-associative when the right power is
the higher, so the table above is the only statement of precedence.
"""
def binary_rule(rows)
  powers = distinct(map((r) -> r[:power], rows))
  choice(
    map(
      fn(p)
        ops = flat_map(filter((r) -> r[:power] == p, rows), spellings)
        body = seq(
          [
            field("left", ref("_expression")),
            field("operator", choice(map(lit, ops))),
            nl,
            field("right", ref("_expression"))
          ]
        )
        if p[1] > first(p)
          prec_left(first(p), body)
        else
          prec_right(first(p), body)
        end
      end,
      powers
    )
  )
end

def if_like(head)
  seq(
    [
      lit(head),
      field("condition", ref("_expression")),
      opt(field("consequence", alias(ref("_body_if"), "body"))),
      opt(field("alternative", choice([ref("elsif"), ref("else")])))
    ]
  )
end

def plain_parameters()
  prec(
    1,
    seq(
      [
        lit("("),
        nl,
        comma_sep(
          painted(
            "parameter",
            ref("identifier"),
            "variable.parameter",
            "parameter"
          )
        ),
        lit(")")
      ]
    )
  )
end

def arrow_parameters()
  seq(
    [
      lit("("),
      opt(
        seq(
          [
            painted(
              "parameter",
              ref("identifier"),
              "variable.parameter",
              "parameter"
            ),
            rep(
              seq(
                [
                  lit(","),
                  painted(
                    "parameter",
                    ref("identifier"),
                    "variable.parameter",
                    "parameter"
                  )
                ]
              )
            )
          ]
        )
      ),
      lit(")")
    ]
  )
end

def nil_or(f)
  ["field", f, ["nil"]]
end

def rescued()
  %w[sym rescued-error]
end

def bound_to_rescued(handler)
  [
    "if_any",
    [["binder"]],
    [
      "list",
      %w[sym let],
      ["list", ["list", %w[field binder], rescued]],
      handler
    ],
    handler
  ]
end

def rescue_lowering()
  kind_clause = [
    "list",
    ["list", %w[sym blue-rescues?], rescued, ["each", ["kind"], ["keyword"]]],
    bound_to_rescued(nil_or("body"))
  ]
  otherwise = [
    "if_any",
    [["otherwise"]],
    ["each", ["otherwise"], bound_to_rescued(nil_or("body"))],
    ["list", %w[sym blue-reraise], rescued]
  ]
  by_kind = [
    "list",
    %w[sym try],
    nil_or("body"),
    [
      "list",
      %w[sym catch],
      ["list", rescued],
      [
        "list",
        %w[sym cond],
        ["each", ["clause"], kind_clause],
        ["list", %w[sym else], otherwise]
      ]
    ]
  ]
  catch_all = [
    "list",
    %w[sym try],
    nil_or("body"),
    [
      "list",
      %w[sym catch],
      ["list", ["each", %w[otherwise binder], ["symbol"]]],
      ["each", ["otherwise"], nil_or("body")]
    ]
  ]
  protected = [
    "if_any",
    [["clause"]],
    by_kind,
    ["if_any", [["otherwise"]], catch_all, nil_or("body")]
  ]
  [
    "if_any",
    [["ensure"]],
    [
      "list",
      %w[sym blue-ensure],
      [
        "list",
        %w[sym try],
        ["list", %w[sym blue-attempted], protected],
        [
          "list",
          %w[sym catch],
          ["list", rescued],
          ["list", %w[sym blue-failed], rescued]
        ]
      ],
      ["list", %w[sym lambda], ["list"], ["each", ["ensure"], nil_or("body")]]
    ],
    protected
  ]
end

def def_body()
  [
    "if_any",
    [["clause"], ["otherwise"], ["ensure"]],
    rescue_lowering,
    nil_or("body")
  ]
end

def rescue_clauses()
  choice(
    [
      seq(
        [
          rep1(field("clause", ref("rescue_clause"))),
          opt(field("otherwise", ref("rescue_all"))),
          opt(field("ensure", ref("ensure_clause")))
        ]
      ),
      seq(
        [
          field("otherwise", ref("rescue_all")),
          opt(field("ensure", ref("ensure_clause")))
        ]
      ),
      field("ensure", ref("ensure_clause"))
    ]
  )
end

def ended_lines(stmt)
  ended = rep1(seq([stmt, rep1(ref("_newline"))]))
  choice([seq([rep1(ref("_newline")), opt(ended)]), ended])
end

def if_lowering(condition)
  ["list", %w[sym if], condition, nil_or("consequence"), %w[field? alternative]]
end

@doc """
doc_char: One character of a doc text's line, read so that no run of three `"`
can form: blue refuses a text that holds three in a row (lex.rs `lex_doc`).

    contains?(doc_char, "[^") #=> true
"""
def doc_char()
  "(?:[^\"\\n]|\"[^\"\\n]|\"\"[^\"\\n])"
end

@doc """
doc_rest: The rest of a doc line after its first character.

    starts_with?(doc_rest, doc_char) #=> true
"""
def doc_rest()
  "#{doc_char}*\"{0,2}"
end

@doc """
doc_first: A doc line's first character after its indentation: not blank.

    contains?(doc_first, "[^ \\t\\r\\n") #=> true
"""
def doc_first()
  "(?:[^ \\t\\r\\n\"]|\"[^\"\\n]|\"\"[^\"\\n])"
end

@doc """
doc_line_pattern: A whole doc line after `indent`, through its newline.

    starts_with?(doc_line_pattern("[ ]+"), "[ ]+") #=> true
"""
def doc_line_pattern(indent)
  "#{indent}(?:#{doc_first}#{doc_rest}|\"{1,2})\\n"
end

@doc """
doc_check_pattern: An indented line that holds an expression, a ` #=> ` and a
value: a doctest's check (doc.rs `examples` splits it at its last ` #=> `).

    contains?(doc_check_pattern, " #=> ") #=> true
"""
def doc_check_pattern()
  "[ \\t]+#{doc_first}#{doc_rest} #=> #{doc_rest}\\n"
end

@doc """
doc_rules: `@moduledoc` and `@doc` (doc.rs): a heredoc whose lines are prose,
blank, or indented, and an indented paragraph holding a check is an example. A
documented definition lowers to the definition, and a module doc to nothing,
as `parse_program` strips both. The closer and the blank line are plain tokens
that the whitespace extra may precede, never immediate tokens that hold the
whitespace themselves: tree-sitter merges such a token's lexical state with
the states of the operators, and then ` *` lexes with its space (55 files of
the differential, 2026-11-03).

    doc_rules[0][:name] #=> "moduledoc"
"""
def doc_rules()
  sep = choice([ref("doc_line"), ref("doc_blank")])
  paragraph = choice([ref("doc_example"), ref("doc_block")])
  [
    rule(
      "moduledoc",
      seq([lit("@moduledoc"), field("text", ref("doc_text"))]),
      ["seq"]
    ),
    rule(
      "documented",
      seq(
        [
          field("doc", ref("doc")),
          rep1(ref("_newline")),
          field(
            "definition",
            choice(
              [
                ref("def"),
                ref("defmacro"),
                ref("record"),
                ref("union"),
                ref("binding")
              ]
            )
          )
        ]
      ),
      %w[field definition]
    ),
    rule("doc", seq([lit("@doc"), field("text", ref("doc_text"))]), nil),
    rule(
      "doc_text",
      seq([ref("doc_open"), opt(ref("doc_content")), ref("doc_close")]),
      nil
    ),
    with(
      rule("doc_open", token(pat("\"\"\"[ \\t\\r]*\\n")), nil),
      :role,
      "punctuation.delimiter.documentation"
    ),
    with(
      rule("doc_close", token(pat("\"\"\"")), nil),
      :role,
      "punctuation.delimiter.documentation"
    ),
    rule(
      "doc_content",
      choice([seq([paragraph, opt(ref("_doc_after"))]), ref("_doc_after")]),
      nil
    ),
    rule(
      "_doc_after",
      seq([rep1(sep), opt(seq([paragraph, opt(ref("_doc_after"))]))]),
      nil
    ),
    with(
      rule("doc_line", immediate(prec(1, pat(doc_line_pattern("")))), nil),
      :role,
      "comment.documentation"
    ),
    rule("doc_blank", token(pat("\\n")), nil),
    rule("doc_code", immediate(prec(1, pat(doc_line_pattern("[ \\t]+")))), nil),
    rule("doc_check", immediate(prec(2, pat(doc_check_pattern))), nil),
    rule(
      "doc_example",
      seq(
        [
          rep(ref("doc_code")),
          ref("doc_check"),
          rep(choice([ref("doc_code"), ref("doc_check")]))
        ]
      ),
      nil
    ),
    with(
      rule("doc_block", rep1(ref("doc_code")), nil),
      :role,
      "markup.raw.block"
    )
  ]
end

@doc """
module_body: What a file holds: top-level statements, a `@moduledoc` first if
it has one, as `parse.rs` refuses one anywhere else.

    module_body[:kind] #=> :choice
"""
def module_body()
  top = ref("_top_statement")
  choice(
    [
      lines(top),
      seq(
        [ref("moduledoc"), opt(seq([rep1(ref("_newline")), opt(lines(top))]))]
      )
    ]
  )
end

@doc """
blue: blue's grammar: its surface and its documentation.

    blue[:name] #=> "blue"
"""
def blue()
  g = surface
  assoc(g, :rules, concat_lists(g[:rules], doc_rules))
end

def surface()
  aliases = filter(
    (a) -> not member?(a, %w[|| && !]),
    flat_map(concat_lists(infix_rows, unary_rows), (r) -> r[:aliases])
  )
  ident = ident_pattern(aliases)
  powers = map((r) -> r[:power], infix_rows)
  postfix = reduce((m, p) -> blue::max(m, p[1]), 0, powers) + 1
  unary = reduce((m, p) -> blue::min(m, first(p)), 0, powers) - 1
  pipe = {op: "|>", power: [0, 1]}
  {
    name: "blue",
    camelcase: "Blue",
    scope: "source.blue",
    file_types: %w[b Bluefile],
    version: "0.1.0",
    description: "blue, emitted from its one grammar spec (kiwari)",
    repository: "https://github.com/pleme-io/blue",
    word: "identifier",
    extras: [pat("[ \\t\\r]"), ref("comment"), ref("expectation")],
    conflicts: [
      %w[_primary _arrow_parameters],
      %w[_arrow_parameters _plain_parameters],
      %w[_arrow_parameters parameters],
      %w[pun_pair pair],
      %w[string _plain_string],
      ["union"]
    ],
    infix: infix_rows,
    unary: unary_rows,
    pipe:,
    reserved: {
      surface: %w[
        if
        begin
        unless
        def
        defmacro
        quote
        unquote
        unquote_splice
        test
        assert
        assert_panics
        fn
        case
        return
      ],
      block: %w[do end else elsif rescue ensure true false nil]
    },
    closers: ["end", ")", "]", "}"],
    injections: [
      inject(
        %w[doc_line doc_blank doc_block],
        nil,
        "markdown",
        {combined: true}
      ),
      inject(%w[doc_code doc_check], "doc_example", "blue", {}),
      inject(["expectation"], nil, "blue", {skip: 3})
    ],
    keywords_painted: [
      %w[if keyword.conditional],
      %w[unless keyword.conditional],
      %w[elsif keyword.conditional],
      %w[else keyword.conditional],
      %w[case keyword.conditional],
      %w[when keyword.conditional],
      %w[def keyword.function],
      %w[defmacro keyword.function],
      %w[fn keyword.function],
      %w[end keyword],
      %w[test keyword],
      %w[assert keyword],
      %w[assert_panics keyword],
      %w[return keyword.return],
      %w[quote keyword],
      %w[unquote keyword],
      %w[unquote_splice keyword],
      %w[begin keyword.exception],
      %w[rescue keyword.exception],
      %w[ensure keyword.exception],
      %w[as keyword.exception],
      %w[and keyword.operator],
      %w[or keyword.operator],
      %w[not keyword.operator],
      ["true", ""],
      ["false", ""],
      ["nil", ""],
      %w[@doc attribute.documentation],
      %w[@moduledoc attribute.documentation]
    ],
    punctuation: [
      %w[( punctuation.bracket],
      %w[) punctuation.bracket],
      ["[", "punctuation.bracket"],
      ["]", "punctuation.bracket"],
      %w[{ punctuation.bracket],
      %w[} punctuation.bracket],
      [",", "punctuation.delimiter"],
      %w[. punctuation.delimiter],
      %w[:: punctuation.delimiter],
      %w[| punctuation.delimiter],
      [concat("#", "{"), "punctuation.special"],
      %w[= operator],
      %w[=> operator],
      %w[** operator],
      %w[-> operator],
      %w[? operator],
      [":", ""],
      ["#", ""],
      ["#=>", ""],
      ["\"", ""],
      [line_break, ""]
    ],
    rules: [
      rule(
        "source_file",
        opt(
          choice([seq([rep1(ref("_newline")), opt(module_body)]), module_body])
        ),
        ["named"]
      ),
      rule("_newline", lit(line_break), nil),
      with(
        rule("comment", token(prec(-1, seq([lit("#"), pat("[^\\n]*")]))), nil),
        :role,
        "comment"
      ),
      with(
        rule("expectation", token(seq([lit("#=>"), pat("[^\\n]*")])), nil),
        :role,
        "punctuation.special.doctest"
      ),
      rule(
        "_top_statement",
        choice(
          [ref("documented"), ref("record"), ref("union"), ref("_statement")]
        ),
        nil
      ),
      with(
        rule("union_head", token(pat("union[ \\t]+#{ident}")), nil),
        :role,
        "keyword"
      ),
      rule(
        "union",
        seq(
          [
            field("head", ref("union_head")),
            lit("="),
            nl,
            field("arms", ref("union_arm")),
            rep(seq([nl, lit("|"), nl, field("arms", ref("union_arm"))]))
          ]
        ),
        [
          "list",
          %w[sym blue-union],
          %w[record_head head],
          [
            "each",
            ["arms"],
            [
              "list",
              %w[sym blue-record],
              %w[record_head name],
              [
                "each",
                ["fields"],
                [
                  "if_kind",
                  "identifier",
                  ["keyword"],
                  ["list", ["each", ["name"], ["keyword"]], %w[field type]]
                ]
              ]
            ]
          ]
        ]
      ),
      rule(
        "union_arm",
        seq(
          [
            field("name", ref("identifier")),
            lit("("),
            nl,
            comma_sep(
              field(
                "fields",
                choice([ref("identifier"), ref("typed_parameter")])
              )
            ),
            lit(")")
          ]
        ),
        nil
      ),
      with(
        rule("record_head", token(pat("record[ \\t]+#{ident}")), nil),
        :role,
        "keyword"
      ),
      rule(
        "record",
        seq(
          [
            field("head", ref("record_head")),
            lit("("),
            nl,
            comma_sep(
              field(
                "fields",
                choice([ref("identifier"), ref("typed_parameter")])
              )
            ),
            lit(")")
          ]
        ),
        [
          "list",
          %w[sym blue-record],
          %w[record_head head],
          [
            "each",
            ["fields"],
            [
              "if_kind",
              "identifier",
              ["keyword"],
              ["list", ["each", ["name"], ["keyword"]], %w[field type]]
            ]
          ]
        ]
      ),
      with(
        with(rule("identifier", pat(ident), ["symbol"]), :role, "variable"),
        :reference,
        true
      ),
      rule(
        "_statement",
        choice([ref("binding"), ref("pattern_binding"), ref("_expression")]),
        nil
      ),
      # `x = v` is a statement, never an expression (parse.rs `statement`).
      rule(
        "binding",
        seq(
          [
            painted("name", ref("identifier"), "variable", "var"),
            lit("="),
            nl,
            field("value", ref("_expression"))
          ]
        ),
        ["list", %w[sym define], %w[field name], %w[field value]]
      ),
      # `[a, *rest] = xs` and `{name:} = m` destructure (parse.rs `statement`).
      rule(
        "pattern_binding",
        seq(
          [
            field("pattern", choice([ref("list"), ref("map")])),
            lit("="),
            nl,
            field("value", ref("_expression"))
          ]
        ),
        ["list", %w[sym blue-bind], %w[field pattern], %w[field value]]
      ),
      rule(
        "_expression",
        choice(
          [
            ref("binary_expression"),
            ref("pipe_expression"),
            ref("rescue_expression"),
            ref("_operand")
          ]
        ),
        nil
      ),
      rule(
        "rescue_expression",
        prec_left(
          -1,
          seq(
            [
              field("left", ref("_expression")),
              lit("rescue"),
              nl,
              field("right", ref("_expression"))
            ]
          )
        ),
        [
          "list",
          %w[sym try],
          %w[field left],
          ["list", %w[sym catch], ["list", %w[sym _]], %w[field right]]
        ]
      ),
      rule("_operand", choice([ref("unary_expression"), ref("_postfix")]), nil),
      # Postfix applies to a postfix chain only: blue's Pratt loop lets the
      # innermost expression take `.name` and `(…)`.
      rule(
        "_postfix",
        choice(
          [ref("call"), ref("send"), ref("index"), ref("try"), ref("_primary")]
        ),
        nil
      ),
      # `f(x)?` returns a refusal from the function (parse.rs `expr_inner`,
      # try_op.rs): `?` touches what it follows.
      rule(
        "try",
        prec(
          postfix,
          seq([field("value", ref("_postfix")), immediate(lit("?"))])
        ),
        ["list", %w[sym blue-try], %w[field value]]
      ),
      # `x[k]` touches what it indexes (parse.rs `expr_inner`): a keyword or a
      # plain string key is `get(x, k)`, any other key is `nth(k, x)` (B0066).
      rule(
        "index",
        prec(
          postfix,
          seq(
            [
              field("object", ref("_postfix")),
              immediate(lit("[")),
              nl,
              choice(
                [
                  field(
                    "key",
                    prec(
                      1,
                      choice(
                        [ref("symbol"), alias(ref("_plain_string"), "string")]
                      )
                    )
                  ),
                  field("position", ref("_expression"))
                ]
              ),
              nl,
              lit("]")
            ]
          )
        ),
        [
          "if_any",
          [["key"]],
          ["list", %w[sym get], %w[field object], %w[field key]],
          ["list", %w[sym nth], %w[field position], %w[field object]]
        ]
      ),
      rule(
        "_primary",
        choice(
          map(
            ref,
            %w[
              integer
              float
              string
              symbol
              true
              false
              nil
              identifier
              qualified_name
              list
              word_list
              map
              parenthesized_expression
              if
              begin
              unless
              def
              defmacro
              case
              lambda
              arrow_lambda
              test
              assert
              assert_panics
              return
              quote
              unquote
              unquote_splice
            ]
          )
        ),
        nil
      ),
      rule(
        "binary_expression",
        binary_rule(infix_rows),
        ["list", %w[callee operator], %w[field left], %w[field right]]
      ),
      rule(
        "pipe_expression",
        prec_left(
          first(pipe[:power]),
          seq(
            [
              field("left", ref("_expression")),
              lit(pipe[:op]),
              nl,
              field("right", ref("_expression"))
            ]
          )
        ),
        %w[thread left right]
      ),
      # Below every infix row: after an expression header (`if a - b`) the
      # binary reading wins, as blue's greedy header does.
      rule(
        "unary_expression",
        prec(
          unary,
          seq(
            [
              field(
                "operator",
                choice(map(lit, flat_map(unary_rows, spellings)))
              ),
              field("operand", ref("_operand"))
            ]
          )
        ),
        ["list", %w[unary operator], %w[field operand]]
      ),
      rule(
        "call",
        prec(
          postfix,
          seq(
            [
              painted_as(
                "function",
                ref("_postfix"),
                %w[identifier qualified_name],
                "function.call"
              ),
              field("arguments", ref("arguments"))
            ]
          )
        ),
        [
          "if_any",
          [%w[arguments * list]],
          ["list", %w[sym apply], %w[field function], %w[field? arguments]],
          ["list", %w[field function], %w[field? arguments]]
        ]
      ),
      rule(
        "send",
        prec_right(
          postfix,
          seq(
            [
              field("receiver", ref("_postfix")),
              lit("."),
              painted("method", ref("identifier"), "function.method.call", ""),
              opt(field("arguments", ref("arguments")))
            ]
          )
        ),
        [
          "if_any",
          [%w[arguments * list]],
          [
            "list",
            %w[sym apply],
            %w[field method],
            %w[field receiver],
            %w[field? arguments]
          ],
          [
            "if_any",
            [["arguments"]],
            [
              "list",
              %w[field method],
              %w[field receiver],
              %w[field? arguments]
            ],
            [
              "list",
              %w[sym blue-field],
              %w[field receiver],
              ["each", ["method"], ["keyword"]]
            ]
          ]
        ]
      ),
      # `f (x)` after a header is a call, not a header and a body.
      rule(
        "arguments",
        prec(
          1,
          seq(
            [
              lit("("),
              nl,
              opt(
                choice(
                  [
                    seq(
                      [
                        positional,
                        nl,
                        rep(seq([lit(","), nl, positional, nl])),
                        opt(seq([lit(","), nl, ref("keyword_arguments")]))
                      ]
                    ),
                    ref("keyword_arguments")
                  ]
                )
              ),
              lit(")")
            ]
          )
        ),
        ["named"]
      ),
      rule(
        "splat",
        seq([lit("*"), field("list", ref("_expression"))]),
        %w[field list]
      ),
      rule(
        "begin",
        seq(
          [
            lit("begin"),
            opt(field("body", alias(ref("_protected_body"), "body"))),
            rescue_clauses,
            lit("end")
          ]
        ),
        rescue_lowering
      ),
      with(
        rule(
          "rescue_clause",
          seq(
            [
              lit("rescue"),
              seq(
                [
                  field("kind", ref("symbol")),
                  rep(seq([lit(","), nl, field("kind", ref("symbol"))]))
                ]
              ),
              opt(seq([lit("as"), field("binder", ref("identifier"))])),
              opt(field("body", alias(ref("_body_rescue"), "body")))
            ]
          ),
          nil
        ),
        :arm,
        true
      ),
      with(
        rule(
          "rescue_all",
          seq(
            [
              lit("rescue"),
              field("binder", ref("identifier")),
              opt(field("body", alias(ref("_body_rescue"), "body")))
            ]
          ),
          nil
        ),
        :arm,
        true
      ),
      with(
        rule(
          "ensure_clause",
          seq(
            [
              lit("ensure"),
              opt(field("body", alias(ref("_body_rescue"), "body")))
            ]
          ),
          nil
        ),
        :arm,
        true
      ),
      rule(
        "parenthesized_expression",
        seq(
          [lit("("), nl, field("expression", ref("_expression")), nl, lit(")")]
        ),
        %w[field expression]
      ),
      rule(
        "list",
        seq(
          [
            lit("["),
            nl,
            comma_sep(choice([ref("_expression"), ref("list_rest")])),
            lit("]")
          ]
        ),
        ["list", %w[sym list], ["named"]]
      ),
      # `*rest` takes the rest of a list in a pattern (parse.rs `list_rest`).
      rule(
        "list_rest",
        seq([lit("*"), painted("name", ref("identifier"), "variable", "var")]),
        ["list", %w[sym blue-splice], %w[field name]]
      ),
      rule(
        "keyword_arguments",
        seq(
          [
            choice(
              [
                field("spread", ref("spread")),
                seq(
                  [
                    choice([ref("pair"), ref("pun_pair")]),
                    nl,
                    rep(seq([lit(","), nl, map_entry, nl])),
                    lit(","),
                    nl,
                    field("spread", ref("spread"))
                  ]
                )
              ]
            ),
            nl,
            rep(
              seq(
                [
                  lit(","),
                  nl,
                  choice([field("spread", ref("spread")), map_entry]),
                  nl
                ]
              )
            )
          ]
        ),
        ["list", %w[sym blue-kwargs], %w[runs spread hash-map]]
      ),
      rule(
        "spread",
        seq([lit("**"), field("map", ref("_expression"))]),
        ["list", %w[sym blue-splice], %w[field map]]
      ),
      rule(
        "map",
        seq(
          [
            lit("{"),
            nl,
            comma_sep(choice([field("spread", ref("spread")), map_entry])),
            lit("}")
          ]
        ),
        [
          "if_any",
          [["spread"]],
          ["list", %w[sym blue-merge], %w[runs spread hash-map]],
          ["list", %w[sym hash-map], ["named"]]
        ]
      ),
      rule(
        "pun_pair",
        field("key", ref("label")),
        ["seq", %w[field key], %w[symbol_of key]]
      ),
      rule(
        "pair",
        seq(
          [field("key", ref("label")), nl, field("value", ref("_expression"))]
        ),
        ["seq", %w[field key], %w[field value]]
      ),
      rule(
        "rocket_pair",
        seq(
          [
            field("key", ref("_expression")),
            nl,
            lit("=>"),
            nl,
            field("value", ref("_expression"))
          ]
        ),
        ["seq", %w[field key], %w[field value]]
      ),
      # One token, so `{def: 1}` is a label although `def` is a keyword.
      with(
        rule("label", token(seq([pat(ident), lit(":")])), ["keyword"]),
        :role,
        "property"
      ),
      # `pkg::` as one token too, so a label cannot take `pkg:` in `{pkg::x => 1}`.
      rule(
        "qualified_name",
        seq(
          [
            choice(
              [
                seq(
                  [
                    painted("package", ref("identifier"), "module", ""),
                    lit("::")
                  ]
                ),
                painted(
                  "package",
                  alias(
                    token(seq([pat("#{ident}(?:::#{ident})*"), lit("::")])),
                    "package"
                  ),
                  "module",
                  ""
                )
              ]
            ),
            field(
              "name",
              choice([ref("identifier"), ref("true"), ref("false"), ref("nil")])
            )
          ]
        ),
        %w[qualify package name]
      ),
      with(rule("integer", pat("[0-9][0-9_]*"), ["lexeme"]), :role, "number"),
      with(
        rule(
          "float",
          token(
            choice(
              [
                pat("[0-9][0-9_]*\\.[0-9][0-9_]*([eE][+-]?[0-9][0-9_]*)?"),
                pat("[0-9][0-9_]*[eE][+-]?[0-9][0-9_]*")
              ]
            )
          ),
          ["lexeme"]
        ),
        :role,
        "number.float"
      ),
      with(
        rule("symbol", token(seq([lit(":"), pat(ident)])), ["keyword"]),
        :role,
        "string.special.symbol"
      ),
      with(
        rule(
          "word_list",
          token(seq([pat("%[wi]\\["), pat("[^\\[\\],\"'\\\\#]*"), lit("]")])),
          ["lexeme"]
        ),
        :role,
        "string"
      ),
      with(rule("true", lit("true"), ["lexeme"]), :role, "boolean"),
      with(rule("false", lit("false"), ["lexeme"]), :role, "boolean"),
      with(rule("nil", lit("nil"), ["lexeme"]), :role, "constant.builtin"),
      with(
        rule(
          "string",
          seq(
            [
              lit("\""),
              rep(
                choice(
                  [
                    ref("string_content"),
                    ref("escape_sequence"),
                    ref("interpolation")
                  ]
                )
              ),
              immediate(lit("\""))
            ]
          ),
          %w[interpolate concat interpolation]
        ),
        :role,
        "string"
      ),
      rule(
        "_plain_string",
        seq(
          [
            lit("\""),
            rep(choice([ref("string_content"), ref("escape_sequence")])),
            immediate(lit("\""))
          ]
        ),
        nil
      ),
      rule(
        "string_content",
        choice(
          [immediate(prec(1, pat("[^\"\\\\#]+"))), immediate(prec(1, lit("#")))]
        ),
        nil
      ),
      with(
        rule(
          "escape_sequence",
          immediate(prec(1, pat("\\\\([ntr\\\\\"0]|u\\{[0-9a-fA-F]+\\})"))),
          nil
        ),
        :role,
        "string.escape"
      ),
      # The inside of `#{…}` is a program of one statement (parse.rs `parse_expr`).
      with(
        rule(
          "interpolation",
          seq(
            [
              immediate(prec(1, lit(concat("#", "{")))),
              nl,
              field("expression", ref("_statement")),
              nl,
              lit("}")
            ]
          ),
          %w[field expression]
        ),
        :role,
        "none"
      ),
      rule(
        "if",
        seq(concat_lists(if_like("if")[:items], [lit("end")])),
        if_lowering(%w[field condition])
      ),
      rule(
        "unless",
        seq(concat_lists(if_like("unless")[:items], [lit("end")])),
        if_lowering(["list", %w[sym not], %w[field condition]])
      ),
      with(
        rule("elsif", if_like("elsif"), if_lowering(%w[field condition])),
        :arm,
        true
      ),
      with(
        rule(
          "else",
          seq([lit("else"), opt(field("body", ref("body")))]),
          nil_or("body")
        ),
        :arm,
        true
      ),
      # A typed signature lowers to `define-typed`, an untyped one to `define`.
      with(
        rule(
          "def",
          seq(
            [
              lit("def"),
              painted("name", ref("identifier"), "function", "function"),
              opt(field("parameters", ref("parameters"))),
              opt(seq([lit("->"), nl, field("return_type", ref("type"))])),
              choice(
                [
                  opt(field("body", ref("body"))),
                  seq(
                    [
                      opt(field("body", alias(ref("_protected_body"), "body"))),
                      rescue_clauses
                    ]
                  )
                ]
              ),
              lit("end")
            ]
          ),
          [
            "if_any",
            [["return_type"], %w[parameters * type]],
            [
              "list",
              %w[sym define-typed],
              [
                "list",
                %w[field name],
                [
                  "each_param",
                  %w[parameters *],
                  [
                    "if_kind",
                    "identifier",
                    ["list", ["param_symbol"], %w[sym dyn]],
                    [
                      "list",
                      ["each", ["name"], ["param_symbol"]],
                      %w[field type]
                    ]
                  ]
                ]
              ],
              ["field", "return_type", %w[sym dyn]],
              def_body
            ],
            [
              "list",
              %w[sym define],
              [
                "list",
                %w[field name],
                ["each_param", %w[parameters *], ["param_symbol"]]
              ],
              def_body
            ]
          ]
        ),
        :scope,
        true
      ),
      rule(
        "parameters",
        prec(
          1,
          seq(
            [
              lit("("),
              nl,
              comma_sep(
                choice(
                  [
                    painted(
                      "parameter",
                      ref("identifier"),
                      "variable.parameter",
                      "parameter"
                    ),
                    ref("typed_parameter")
                  ]
                )
              ),
              lit(")")
            ]
          )
        ),
        ["named"]
      ),
      rule(
        "typed_parameter",
        seq(
          [
            painted("name", ref("label"), "variable.parameter", ""),
            nl,
            field("type", ref("type"))
          ]
        ),
        nil
      ),
      rule(
        "type",
        prec_right(
          0,
          seq(
            [
              painted(
                "name",
                choice([ref("identifier"), ref("qualified_name")]),
                "type",
                ""
              ),
              opt(field("arguments", ref("arguments"))),
              opt(seq([lit("->"), nl, field("answer", ref("type"))]))
            ]
          )
        ),
        [
          "if_any",
          [["answer"]],
          [
            "list",
            %w[field name],
            %w[field arguments],
            %w[sym ->],
            %w[field answer]
          ],
          [
            "if_any",
            [["arguments"]],
            ["list", %w[field name], %w[field arguments]],
            %w[field name]
          ]
        ]
      ),
      with(
        rule(
          "defmacro",
          seq(
            [
              lit("defmacro"),
              painted("name", ref("identifier"), "function.macro", "macro"),
              opt(
                field(
                  "parameters",
                  alias(ref("_plain_parameters"), "parameters")
                )
              ),
              opt(field("body", ref("body"))),
              lit("end")
            ]
          ),
          [
            "list",
            %w[sym defmacro],
            %w[field name],
            ["list", %w[field? parameters]],
            nil_or("body")
          ]
        ),
        :scope,
        true
      ),
      rule("_plain_parameters", plain_parameters, nil),
      rule("_arrow_parameters", arrow_parameters, nil),
      # `case` compares with `equal?` against a subject bound once.
      rule(
        "case",
        seq(
          [
            lit("case"),
            field("subject", ref("_expression")),
            nl,
            choice(
              [
                seq(
                  [
                    rep1(field("arm", ref("when"))),
                    opt(field("default", ref("else")))
                  ]
                ),
                field("default", ref("else"))
              ]
            ),
            lit("end")
          ]
        ),
        [
          "list",
          %w[sym let],
          ["list", ["list", %w[sym case-subject], %w[field subject]]],
          [
            "list",
            %w[sym cond],
            [
              "each",
              ["arm"],
              [
                "list",
                [
                  "list",
                  %w[sym equal?],
                  %w[sym case-subject],
                  %w[field pattern]
                ],
                nil_or("body")
              ]
            ],
            ["list", %w[sym else], ["field", "default", ["nil"]]]
          ]
        ]
      ),
      with(
        rule(
          "when",
          seq(
            [
              lit("when"),
              nl,
              field("pattern", ref("_expression")),
              opt(field("body", alias(ref("_body_when"), "body")))
            ]
          ),
          nil
        ),
        :arm,
        true
      ),
      with(
        rule(
          "lambda",
          seq(
            [
              lit("fn"),
              opt(
                field(
                  "parameters",
                  alias(ref("_plain_parameters"), "parameters")
                )
              ),
              opt(field("body", ref("body"))),
              lit("end")
            ]
          ),
          [
            "list",
            %w[sym lambda],
            ["list", %w[field? parameters]],
            nil_or("body")
          ]
        ),
        :scope,
        true
      ),
      with(
        rule(
          "arrow_lambda",
          prec_right(
            -1,
            seq(
              [
                field(
                  "parameters",
                  alias(ref("_arrow_parameters"), "parameters")
                ),
                lit("->"),
                nl,
                field("body", ref("_expression"))
              ]
            )
          ),
          [
            "list",
            %w[sym lambda],
            ["list", %w[field? parameters]],
            %w[field body]
          ]
        ),
        :scope,
        true
      ),
      rule(
        "test",
        seq(
          [
            lit("test"),
            field("name", alias(ref("_plain_string"), "string")),
            opt(seq([lit(","), nl, field("declaration", ref("map"))])),
            opt(field("body", ref("body"))),
            lit("end")
          ]
        ),
        [
          "list",
          %w[sym deftest],
          %w[field name],
          [
            "if_any",
            [["declaration"]],
            ["list", %w[sym blue-test-meta], %w[field declaration]],
            ["seq"]
          ],
          nil_or("body")
        ]
      ),
      rule(
        "assert",
        prec_right(
          0,
          seq([lit("assert"), field("expression", ref("_expression"))])
        ),
        [
          "list",
          %w[sym blue-assert],
          ["quote", %w[field expression]],
          %w[field expression]
        ]
      ),
      rule(
        "assert_panics",
        prec_right(
          0,
          seq([lit("assert_panics"), field("expression", ref("_expression"))])
        ),
        [
          "list",
          %w[sym blue-assert-panics],
          ["quote", %w[field expression]],
          ["list", %w[sym lambda], ["list"], %w[field expression]]
        ]
      ),
      rule(
        "return",
        prec_right(
          0,
          seq([lit("return"), opt(field("value", ref("_expression")))])
        ),
        ["list", %w[sym return], %w[field? value]]
      ),
      rule(
        "quote",
        seq([lit("quote"), opt(field("body", ref("body"))), lit("end")]),
        ["quasiquote", nil_or("body")]
      ),
      rule(
        "unquote",
        seq(
          [
            lit("unquote"),
            lit("("),
            nl,
            field("expression", ref("_expression")),
            nl,
            lit(")")
          ]
        ),
        ["unquote", %w[field expression]]
      ),
      rule(
        "unquote_splice",
        seq(
          [
            lit("unquote_splice"),
            lit("("),
            nl,
            field("expression", ref("_expression")),
            nl,
            lit(")")
          ]
        ),
        ["unquote_splice", %w[field expression]]
      ),
      rule("body", block(ref("_statement")), %w[block begin]),
      rule("_body_if", block(ref("_statement")), nil),
      rule("_body_when", block(ref("_statement")), nil),
      rule("_body_rescue", block(ref("_statement")), nil),
      rule("_protected_body", ended_lines(ref("_statement")), nil)
    ]
  }
end

# ── tests ──────────────────────────────────────────────────────────────────

def tiny(rules, punctuation)
  {
    name: "tiny",
    word: "word",
    extras: [pat("\\s")],
    infix: [],
    unary: [],
    pipe: {op: "|>", power: [0, 1]},
    reserved: {surface: [], block: []},
    closers: ["end"],
    keywords_painted: [],
    punctuation:,
    rules:
  }
end

test "prec_with names the associativity the three precedence words fix"
  assert prec_with(:none, 0, seq([])) == prec(0, seq([]))
  assert prec_with(:right, 3, ref("x")) == prec_right(3, ref("x"))
  assert prec_with(:left, 2, lit("a")) ==
    {kind: :prec, assoc: :left, level: 2, item: lit("a")}
  assert js(prec_with(:left, 2, ref("x"))) == "prec.left(2, $.x)"
end

test "a grammar with no rules renders the frame and nothing in it"
  js = tree_sitter_js(tiny([], []))
  assert contains?(js, "module.exports = grammar({")
  assert contains?(js, join_lines(["  rules: {", "  },"]))
  assert unpainted(tiny([], [])) == []
end

test "a rule renders as the tree-sitter call its constructor names"
  r = rule(
    "word",
    prec_left(2, seq([lit("a'\\"), opt(pat("x/y")), field("f", ref("_z"))])),
    nil
  )
  assert js(r[:body]) ==
    "prec.left(2, seq('a\\'\\\\', optional(/x\\/y/u), field('f', $._z)))"
end

test "blue's grammar paints every literal it uses, and folds each closed form"
  g = blue
  assert unpainted(g) == []
  assert contains?(folds(g), "(def)")
  assert contains?(folds(g), "(case)")
  assert contains?(folds(g), "(interpolation)") == false
end

test "every visible rule of blue's lowers, but the parts its parent reads"
  g = blue
  parts = map((r) -> r[:name], filter((r) -> r[:lower].nil?, visible(g)))
  assert parts ==
    %w[
      comment
      expectation
      union_head
      union_arm
      record_head
      rescue_clause
      rescue_all
      ensure_clause
      string_content
      escape_sequence
      typed_parameter
      when
      doc
      doc_text
      doc_open
      doc_close
      doc_content
      doc_line
      doc_blank
      doc_code
      doc_check
      doc_example
      doc_block
    ]
end

test "a doc's prose is injected as Markdown and its examples as blue"
  q = injections(blue)
  assert contains?(
    q,
    "([(doc_line) (doc_blank) (doc_block)] @injection.content (#set! injection.language \"markdown\") (#set! injection.combined))"
  )
  assert contains?(
    q,
    "((doc_example [(doc_code) (doc_check)] @injection.content) (#set! injection.language \"blue\"))"
  )
  assert contains?(
    q,
    "((expectation) @injection.content (#offset! @injection.content 0 3 0 0) (#set! injection.language \"blue\"))"
  )
end

test "an injection naming a node no rule makes is refused, and no injections render a header alone"
  g = assoc(blue, :injections, [inject(["doc_lines"], nil, "markdown", {})])
  assert begin
    injections(g)
  rescue e
    error?(e)
  end == true
  assert injections(assoc(blue, :injections, [])) ==
    unlines(
      [
        generated_by(";"),
        "; Text that is another language's source: a doc's prose is Markdown, its examples blue."
      ]
    )
end

test "a documented definition lowers to the definition and a module doc to nothing"
  rows = filter(
    (r) -> member?(r[:name], %w[moduledoc documented]),
    blue[:rules]
  )
  assert map((r) -> r[:lower], rows) == [["seq"], %w[field definition]]
end

test "the doc markers and delimiters are painted, and an expectation is not a comment"
  h = highlights(blue)
  assert contains?(h, "[\"@moduledoc\" \"@doc\"] @attribute.documentation")
  assert contains?(h, "(doc_line) @comment.documentation")
  assert contains?(h, "(doc_open) @punctuation.delimiter.documentation")
  assert contains?(h, "(expectation) @punctuation.special.doctest")
end

test "a literal with no role is refused by every renderer"
  bad = tiny([rule("word", lit("?!"), nil)], [])
  assert unpainted(bad) == ["?!"]
  assert begin
    highlights(bad)
  rescue e
    error?(e)
  end == true
  assert begin
    tree_sitter_js(bad)
  rescue e
    error?(e)
  end == true
  assert unpainted(tiny([rule("word", lit("?!"), nil)], [["?!", ""]])) == []
end

test "render names the artifacts it makes when asked for another"
  assert begin
    render(blue, "grammar.json")
  rescue e
    error?(e)
  end == true
  assert starts_with?(render(blue, "folds.scm"), "; Generated")
end

test "choice and rep build the node their name says and expose their parts"
  assert choice([lit("a"), ref("b")]) ==
    {kind: :choice, items: [lit("a"), ref("b")]}
  assert choice([]) == {kind: :choice, items: []}
  assert rep(lit("a")) == {kind: :rep, item: lit("a")}
  assert parts(choice([lit("a"), ref("b")])) == [lit("a"), ref("b")]
  assert parts(choice([])) == []
  assert parts(rep(ref("x"))) == [ref("x")]
end

test "choice and rep render as the tree-sitter calls they are named for"
  assert js(choice([lit("a"), ref("b")])) == "choice('a', $.b)"
  assert js(rep(lit("a"))) == "repeat('a')"
  assert js(rep(choice([lit("a"), lit("b")]))) == "repeat(choice('a', 'b'))"
  assert js(choice([lit("a")])) == "choice('a')"
end

test "literals lists each literal the rules use once, in first-use order"
  g = {
    rules: [
      rule("a", seq([lit("x"), lit("y"), lit("x")]), nil),
      rule("b", choice([lit("y"), pat("p"), opt(lit("z"))]), nil),
      rule("c", rep(field("f", prec_left(1, lit("w")))), nil)
    ]
  }
  assert literals(g) == %w[x y z w]
end

test "literals of a grammar with no rule, or only patterns and refs, is empty"
  assert literals({rules: []}) == []
  assert literals({rules: [rule("a", seq([pat("p"), ref("b")]), nil)]}) == []
end

test "blue's grammar uses its keywords as literals"
  ls = literals(blue)
  assert member?("def", ls)
  assert member?("end", ls)
  assert distinct(ls) == ls
end

test "a grammar with no pipe operator paints its literals without one"
  g = assoc(
    tiny([rule("word", lit("x"), nil)], [%w[x punctuation]]),
    :pipe,
    nil
  )
  assert operator_spellings(g) == []
  assert unpainted(g) == []
  assert operator_spellings(tiny([], [])) == ["|>"]
end

test "an empty spec gives an empty grammar, in Lark and in GBNF"
  assert lark(canonical({rules: []})) == ""
  assert gbnf(canonical({rules: []})) == ""
  assert lark(canonical(tiny([], []))) == ""
  assert gbnf(canonical(tiny([], []))) == ""
end

test "the canonical grammar keeps no spelling a B-code refuses, and blue's still reads each"
  gone = refused(blue)
  assert member?("&&", gone)
  assert member?("≡", gone)
  assert every?((s) -> member?(s, literals(blue)), gone)
  kept = literals(canonical(blue))
  assert filter((s) -> member?(s, kept), gone) == []
  assert member?("and", kept)
  assert refused(canonical(blue)) == []
end

test "`a && b` has no literal in the canonical Lark and GBNF, and `and` has one"
  l = lark(canonical(blue))
  g = gbnf(canonical(blue))
  assert contains?(l, "\"and\"")
  assert contains?(g, "\"and\"")
  assert contains?(l, "\"&&\"") == false
  assert contains?(g, "\"&&\"") == false
  assert contains?(tree_sitter_js(blue), "'&&'")
end

test "a rule left matching nothing leaves, and every reference to it"
  g = tiny(
    [
      rule("word", choice([ref("gone"), lit("x")]), nil),
      rule("gone", lit("&&"), nil)
    ],
    [%w[x punctuation], %w[&& operator]]
  )
  c = canonical(assoc(g, :infix, [{op: "and", aliases: ["&&"]}]))
  assert map((r) -> r[:name], c[:rules]) == ["word"]
  assert first(c[:rules])[:body] == choice([lit("x")])
end

test "blue's GBNF has no left recursion and holds words to the reserved ones"
  table = left_free(
    map(
      (r) -> {name: r[:name], alts: alts_of(r[:body])},
      canonical(blue)[:rules]
    )
  )
  assert left_recursive(table) == []
  assert left_recursive(
    map(
      (r) -> {name: r[:name], alts: alts_of(r[:body])},
      canonical(blue)[:rules]
    )
  ) != []
  g = gbnf(canonical(blue))
  assert starts_with?(g, "# Generated")
  assert contains?(g, "root ::= source-file ws")
  assert contains?(
    g,
    "identifier ::= ws (\"i\" (\"f\" ([\\U00000041-\\U0000005A\\U00000061-\\U0000007A"
  )
end

test "a pattern reads its escapes and refuses one it does not know"
  assert py_re(re_parse("[^\\x00-\\x1F\\p{Cc}]")) ==
    "[^\\U00000000-\\U0000001F\\U00000000-\\U0000001F\\U0000007F-\\U0000009F]"
  assert gbnf_re(re_parse("\\u{10FFFF}")) == "\"\\U0010FFFF\""
  assert py_re(re_parse("\\.")) == "\\."
  assert begin
    re_parse("\\w")
  rescue e
    e.kind
  end == :kiwari_pattern
  assert begin
    re_parse("(a")
  rescue e
    e.kind
  end == :kiwari_pattern
end

test "a token naming a rule is refused, and a literal token reads as its characters"
  assert py_re(token_re(seq([lit("#=>"), pat("[^\\n]*")]))) ==
    "#=>(?:[^\\U0000000A])*"
  assert begin
    token_re(seq([ref("x")]))
  rescue e
    e.kind
  end == :kiwari_token
end

test "a quote in a Lark pattern is written by its code"
  assert py_char({re: :char, text: "\""}, "") == "\\x22"
  assert py_re(re_parse("[\\\\\"]")) == "[\\\\\\x22]"
end

test "a pattern reads every form blue's grammar uses and refuses a broken one"
  refusal = fn(f)
    begin
      f()
      nil
    rescue e
      e.kind
    end
  end
  assert refusal(() -> re_parse("a)")) == :kiwari_pattern
  assert refusal(() -> re_parse("\\u{12")) == :kiwari_pattern
  assert refusal(() -> re_parse("[ab")) == :kiwari_pattern
  assert refusal(() -> re_parse("\\p{Nope}")) == :kiwari_pattern
  assert py_re(re_parse(".")) == "[^\\U0000000A]"
  assert py_re(re_parse("\\t\\r\\d")) ==
    "\\U00000009\\U0000000D[\\U00000030-\\U00000039]"
  assert py_re(re_parse("[\\s]")) == py_re(re_parse("\\s"))
  assert py_re(re_parse("a{2}b{2,}c+d?e{1,3}")) ==
    "(?:a){2}(?:b){2,}(?:c)+(?:d)?(?:e){1,3}"
  assert gbnf_re(re_parse("a|")) == "(\"a\" | \"\")"
  assert py_re({re: :cat, items: [{re: :char, text: line_break}]}) == "\\n"
  assert gbnf_re({re: :cat, items: [{re: :char, text: line_break}]}) ==
    "\"\\n\""
  assert gbnf_re(re_parse("[\\-\\]]")) == "[\\x2D\\x5D]"
end

test "a token reads every combinator, and the renderers refuse what they cannot write"
  refusal = fn(f)
    begin
      f()
      nil
    rescue e
      e.kind
    end
  end
  t = token_re(choice([lit("a"), rep(lit("b")), rep1(lit("c")), opt(lit("d"))]))
  assert py_re(t) == "(?:a|(?:b)*|(?:c)+|(?:d)?)"
  assert refusal(() -> lark_ignore(ref("rule"), [])) == :kiwari_extra
  assert gbnf_item(seq([]), false) == "\"\""
  assert gbnf_item(rep1(lit("a")), true) == "(\"a\")+"
  assert reserved_words({}) == []
  assert refusal(
    () -> gbnf(tiny([rule("ws", lit("x"), nil)], [%w[x punctuation]]))
  ) == :kiwari_gbnf
  assert refusal(() -> without_points(re_parse("ab"), [1])) == :kiwari_word
  assert refusal(() -> word_parts(re_parse("a"))) == :kiwari_word
  assert py_re(without_points(re_parse("[^a]"), [98])) == "[^a\\U00000062]"
end

test "a loop past a part that can match nothing is refused, not left for GBNF to find"
  refusal = fn(f)
    begin
      f()
      nil
    rescue e
      e.kind
    end
  end
  table = [{name: "a", alts: [[opt(lit("x")), ref("a"), lit("y")], [lit("z")]]}]
  assert left_recursive(table) == ["a"]
  assert refusal(() -> left_free(table)) == :kiwari_left_recursion
end

test "pruning takes out every combinator a refused spelling leaves empty"
  gone = ["&&"]
  assert pruned(choice([lit("&&")]), gone, []).nil?
  assert pruned(rep(lit("&&")), gone, []) == seq([])
  assert pruned(rep1(lit("&&")), gone, []).nil?
  assert pruned(field("f", lit("x")), gone, []) == field("f", lit("x"))
  assert pruned(pat("x"), gone, []) == pat("x")
end

test "a word that is a reserved word's prefix, or past one, stays a word"
  parts = word_parts(re_parse("[a-z][a-z]*"))
  node = word_node(parts, %w[if ifx], "")
  assert starts_with?(node, "(\"i\" (\"f\" (\"x\" (")
end

test "a word pattern that is one character alone is refused"
  assert begin
    word_parts(re_hex("41"))
    nil
  rescue e
    e.kind
  end == :kiwari_word
end

test "a pattern is read atom by atom, and the empty pattern is an empty branch"
  refusal = fn(f)
    begin
      f()
      nil
    rescue e
      e.kind
    end
  end
  assert re_alt([], 0) == [{re: :cat, items: []}, 0]
  assert re_cat([], 0, []) == [{re: :cat, items: []}, 0]
  assert re_cat(chars("a)"), 0, []) ==
    [{re: :cat, items: [{re: :char, text: "a"}]}, 1]
  assert size(first(re_alt(chars("a|b|c"), 0))[:items]) == 3
  assert re_atom(chars("(a)"), 0)[1] == 3
  assert re_atom(chars("."), 0) ==
    [{re: :class, negated: true, ranges: [[re_hex("A"), re_hex("A")]]}, 1]
  assert re_class(chars("[]"), 1) ==
    [{re: :class, negated: false, ranges: []}, 2]
  assert re_ranges(chars("a-]"), 0, []) ==
    [
      [
        [{re: :char, text: "a"}, {re: :char, text: "a"}],
        [{re: :char, text: "-"}, {re: :char, text: "-"}]
      ],
      3
    ]
  assert re_ranges(chars("\\d]"), 0, []) == [[[re_hex("30"), re_hex("39")]], 3]
  assert re_class_char(chars("\\x41"), 0) == [re_hex("41"), 4]
  assert re_named("Cc")[:ranges] ==
    [[re_hex("0"), re_hex("1F")], [re_hex("7F"), re_hex("9F")]]
  assert refusal(() -> re_named("Nope")) == :kiwari_pattern
  assert re_escape(chars("u{10FFFF}"), 0) == [re_hex("10FFFF"), 9]
  assert re_escape(chars("n"), 0) == [re_hex("A"), 1]
  assert refusal(() -> re_escape([], 0)) == :kiwari_pattern
  assert re_find(chars("{}"), 0, "}") == 1
  assert refusal(() -> re_find(chars("{"), 0, "}")) == :kiwari_pattern
  assert re_between(chars("ab"), 0, 1) == ""
  assert re_hex("a") == {re: :char, hex: "A"}
  assert re_rep(re_hex("41"), 1, 1)[:max] == 1
  assert re_quantified(chars("a{2,}"), re_hex("41"), 1) ==
    [re_rep(re_hex("41"), 2, nil), 5]
  assert re_quantified(chars("a{x}"), re_hex("41"), 1) == [re_hex("41"), 1]
  assert map(
    re_bounds,
    [
      re_rep(nil, 1, nil),
      re_rep(nil, 0, 1),
      re_rep(nil, 3, nil),
      re_rep(nil, 2, 2)
    ]
  ) == ["+", "?", "{3,}", "{2}"]
  assert map(first, unicode_classes) == %w[White_Space Cc d]
end

test "Lark and GBNF write each character and literal by the escape their reader takes"
  refusal = fn(f)
    begin
      f()
      nil
    rescue e
      e.kind
    end
  end
  assert hex8("0") == "\\U00000000"
  assert hex8("10FFFF") == "\\U0010FFFF"
  assert map(first, controls) == [line_break, "\t", "\r"]
  assert control_escape(line_break) == "\\n"
  assert control_escape("").nil?
  assert gbnf_char(re_hex("41"), false) == "\\U00000041"
  assert gbnf_char({re: :char, text: "\""}, false) == "\\x22"
  assert gbnf_char({re: :char, text: "]"}, false) == "]"
  assert gbnf_char({re: :char, text: "\t"}, true) == "\\t"
  assert text_literal("a\\b") == "\"a\\\\b\""
  assert text_literal(line_break) == "\"\\n\""
  assert char_range(%w[a z], (c) -> c) == "a-z"
  assert lexical?(rule("x", prec(1, pat("a")), nil))
  assert lexical?(rule("x", immediate(lit("a")), nil))
  assert lexical?(rule("x", lit("a"), nil)) == false
  assert lark_item(lit("a"), []) == "\"a\""
  assert lark_item(ref("x"), []) == "x"
  assert lark_item(choice([lit("a"), rep1(ref("b"))]), ["b"]) ==
    "(\"a\" | (B)+)"
  assert lark_item(field("f", rep(lit("a"))), []) == "(\"a\")*"
  assert lark_item(token(lit("a")), []) == "/a/"
  assert starts_with?(lark_ignore(pat("\\s"), []), "%ignore /[")
  assert refusal(() -> lark_ignore(lit("a"), ["a"])) == :kiwari_extra
end

test "left recursion is found past every part that can match nothing, and becomes a tail"
  assert unwrapped(prec(1, field("f", ref("a")))) == ref("a")
  assert items_of(choice([lit("a")])) == [choice([lit("a")])]
  assert nullable?(choice([lit("a"), rep(lit("b"))]), [])
  assert nullable?(rep1(opt(lit("a"))), [])
  assert nullable?(ref("a"), []) == false
  assert nullable?(token(lit("a")), []) == false
  assert nullable_rules([{name: "a", alts: [[ref("a")]]}], []) == []
  assert left_refs(choice([ref("a"), seq([ref("b"), ref("c")])]), []) == %w[a b]
  assert left_refs(field("f", ref("a")), []) == ["a"]
  assert leading_refs([opt(ref("a")), lit("x"), ref("b")], []) == ["a"]
  table = [
    {name: "a", alts: [[ref("b"), lit("x")], [lit("1")]]},
    {name: "b", alts: [[ref("a"), lit("y")]]}
  ]
  edges = left_edges(table)
  assert edges["a"] == ["b"]
  assert edges["b"] == ["a"]
  assert left_reach(edges, ["a"], ["a"]) == ["a"]
  assert left_reach(edges, ["b"], []) == %w[b a]
  assert opens_with?([lit("e")], "e") == false
  assert opens_with?([ref("f")], "e") == false
  assert alts_named(table, "b") == [[ref("a"), lit("y")]]
  assert replaced([], "a", table) == []
  assert map((r) -> r[:name], replaced([{name: "a", alts: []}], "a", table)) ==
    %w[a b]
  assert trimmed([]) == []
  assert without_left_recursion([{name: "e", alts: []}], "e", [[lit("1")]]) ==
    [{name: "e", alts: [[lit("1")]]}]
  assert left_recursive(table) == %w[a b]
  assert left_recursive(paull(table, %w[a b], [])) == []
  assert paull(table, [], []) == table
end

test "GBNF names rules without `_`, and a code point survives the round trip"
  assert gbnf_name("") == ""
  assert gbnf_name("a") == "a"
  assert spaced("", false) == "ws "
  assert gbnf_extra({rules: []}, pat("a")) == "(\"a\")"
  assert gbnf_alt([opt(lit("a"))]) == "(ws \"a\")?"
  assert reserved_words({reserved: {block: ["do"]}}) == ["do"]
  assert reserved_words({reserved: {}}) == []
  assert code_point(point_char(8801)) == 8801
  assert code_point(re_hex("0")) == 0
  assert point_char(16) == re_hex("10")
  assert range_without(97, 97, []) == [[point_char(97), point_char(97)]]
  assert range_without(97, 99, [97, 98, 99]) == []
end

test "a rule that refers only to rules a refused spelling left empty leaves too"
  assert live_rules([], [], []) == []
  kept = live_rules(
    [
      rule("a", lit("&&"), nil),
      rule("b", seq([ref("a"), lit("x")]), nil),
      rule("c", choice([ref("b"), lit("y")]), nil)
    ],
    ["&&"],
    []
  )
  assert map((r) -> r[:name], kept) == ["c"]
  assert first(kept)[:body] == choice([lit("y")])
end
