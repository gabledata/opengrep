(* Gable modification notice. This file was changed by Gable.ai:
     2026-11-20  Keep dotted and numeric keys of Python mapping patterns
     2026-11-24  Represent Python mapping patterns as open map patterns
     2026-12-01  Keep the entries of a mapping pattern aliased in a class pattern
     2026-11-19  Preserve JavaScript destructuring defaults in the generic AST
     2026-11-24  Document the v1 default encoding and test defaults per form
     2026-12-01  Keep computed keys in JavaScript object patterns
     2026-12-08  Leave symbolic values out of the v1 AST export
   See GABLE-MODIFICATIONS.md. End of Gable modification notice. *)
open Common
open Fpath_.Operators
module E = Core_error

let t = Testo.create

(*****************************************************************************)
(* Purpose *)
(*****************************************************************************)
(* Unit (and integration) tests exercising the parsers *)

(*****************************************************************************)
(* Constants *)
(*****************************************************************************)

(* ran from the root of the semgrep repository *)
let tests_path = Fpath.v "tests"
let tests_path_parsing = tests_path / "parsing"
let tests_path_parsing_missing = tests_path / "parsing_missing"
let tests_path_parsing_partial = tests_path / "parsing_partial"
let tests_path_parsing_todo = tests_path / "parsing_todo"

(*****************************************************************************)
(* Helpers *)
(*****************************************************************************)

type error_tolerance = Strict | Missing_tokens | Partial_parsing | Todo

(*
   Strict parsing: errors due to missing (inserted) tokens are not tolerated
   in these tests.
*)
let parsing_tests_for_lang ?expected_outcome files lang =
  files
  |> List_.map (fun file ->
         Testo.create ?expected_outcome ~tags:(Test_tags.tags_of_lang lang)
           (Filename.basename file) (fun () ->
             Parse_target.parse_and_resolve_name_strict lang (Fpath.v file)
             |> ignore))

(* Parsing is expected to succeed with only tolerable parsing errors
   (assumed to be "missing token" nodes inserted by tree-sitter) *)
let missing_tokens_tests_for_lang files lang =
  files
  |> List_.map (fun file ->
         Testo.create ~tags:(Test_tags.tags_of_lang lang)
           (Filename.basename file) (fun () ->
             let { Parsing_result2.errors; tolerated_errors; _ } =
               Parse_target.parse_and_resolve_name lang (Fpath.v file)
             in
             (match errors with
             | [] -> ()
             | _ ->
                 Alcotest.fail
                   ("parsing errors: " ^ Parsing_result2.format_errors errors));
             match tolerated_errors with
             | [] -> Alcotest.fail "no 'missing token' errors. Was it fixed?"
             | _ :: _ ->
                 print_endline
                   ("tolerated errors: "
                   ^ Parsing_result2.format_errors tolerated_errors)))

(* Parsing is expected to fail with at least one parsing error. *)
let partial_parsing_tests_for_lang files lang =
  files
  |> List_.map (fun file ->
         Testo.create ~tags:(Test_tags.tags_of_lang lang)
           ~expected_outcome:
             (Should_fail
                "tree-sitter parsing error is expected: skipped tokens or \
                 missing tokens") (Filename.basename file) (fun () ->
             let { Parsing_result2.errors; tolerated_errors; _ } =
               Parse_target.parse_and_resolve_name lang (Fpath.v file)
             in
             let all_errors = errors @ tolerated_errors in
             match all_errors with
             | [] -> ()
             | _ ->
                 Alcotest.fail
                   ("parsing errors: "
                   ^ Parsing_result2.format_errors all_errors)))

let parsing_tests_for_lang error_tolerance files lang =
  match error_tolerance with
  | Strict -> parsing_tests_for_lang files lang
  | Missing_tokens -> missing_tokens_tests_for_lang files lang
  | Partial_parsing -> partial_parsing_tests_for_lang files lang
  | Todo ->
      parsing_tests_for_lang ~expected_outcome:(Should_fail "to do") files lang

(*****************************************************************************)
(* Tests *)
(*****************************************************************************)

let pack_parsing_tests_for_lang ?(error_tolerance = Strict) lang =
  let slang = Lang.show lang in
  let dir = Lang.to_lowercase_alnum lang in
  let exts = Lang.ext_of_lang lang in
  let dir, subcategory =
    match error_tolerance with
    | Strict -> (tests_path_parsing / dir, None)
    | Missing_tokens -> (tests_path_parsing_missing / dir, Some "missing tokens")
    | Partial_parsing ->
        (tests_path_parsing_partial / dir, Some "partial parsing")
    | Todo -> (tests_path_parsing_todo / dir, None)
  in
  let check_ext file =
    if
      not
        (List.exists
           (fun ext ->
             let regex = spf {|.*%s$|} (Str.quote ext) in
             file =~ regex)
           exts)
    then
      failwith (spf "Unrecognized extension for file %s for lang %s" file slang)
  in
  (* Get all files then check extensions *)
  let pattern = spf "%s/**/*" !!dir in
  let files = Common2.glob pattern in
  if files =*= [] then
    (* No test files found; return an empty suite rather than crashing *)
    []
  else begin
    List.iter check_ext files;
    let tests = parsing_tests_for_lang error_tolerance files lang in
    (match subcategory with
    | None -> tests
    | Some cat -> Testo.categorize cat tests)
    |> Testo.categorize slang
  end

(* Note that here we also use tree-sitter to parse; certain files were not
 * parsing with pfff but parses here
 *)
let lang_parsing_tests langs_with_error_tolerance : Testo.t list =
  langs_with_error_tolerance
  |> List_.map (fun (lang, error_tolerance) ->
         pack_parsing_tests_for_lang ~error_tolerance lang)
  |> Testo.categorize_suites "lang parsing"

(* It's important that our parsers generate classic parsing errors
 * exns (e.g., Parsing_error, Lexical_error), otherwise semgrep
 * will report some "Fatal error" and abort.
 *)
let parsing_error_tests () =
  let dir = tests_path / "parsing_errors" in
  let tags_of_file file =
    match Fpath.to_string file with
    (* For some reason, we can get a `Parsing_error.Syntax_error
       from this test in JS, despite the fact that the `try` makes this
       blatantly impossible.
       I suspect a `jsoo` bug.
    *)
    | file when file =~ ".*/foo.c" -> [ Test_tags.todo_js ]
    | _ -> []
  in
  Testo.categorize "Parsing error detection"
    (let tests = Common2.glob (spf "%s/*" !!dir) in
     tests |> Fpath_.of_strings
     |> List_.map (fun file ->
            t ~tags:(tags_of_file file) (Fpath.basename file) (fun () ->
                try
                  let lang = Lang.lang_of_filename_exn file in
                  let res = Parse_target.just_parse_with_lang lang file in
                  if res.skipped_tokens =*= [] then
                    Alcotest.fail
                      "it should raise a standard parsing error exn or return \
                       partial errors "
                with
                | Parsing_error.Lexical_error _
                | Parsing_error.Syntax_error _ ->
                    ())))

let parsing_rules_tests () =
  let dir = tests_path / "rule_formats" in
  Testo.categorize "Parsing rules"
    (let tests =
       Common2.glob (spf "%s/*.yaml" !!dir)
       @ Common2.glob (spf "%s/*.json" !!dir)
       (* skipped for now to avoid adding jsonnet as a dependency in our
        * CI: Common2.glob (spf "%s/*.jsonnet" dir)
        *)
     in
     tests |> Fpath_.of_strings
     |> List_.map (fun file ->
            t (Fpath.basename file) (fun () ->
                let res = Parse_rule.parse file in
                match res with
                | Ok _ -> ()
                | Error err ->
                    failwith
                      (spf "error %s while parsing %s" (Rule_error.show err)
                         !!file))))

(* Opengrep does not support supply-chain rules: a rule matching on the
 * project's dependencies is skipped, and the other rules of its file load.
 *)
let supply_chain_rules_tests () =
  let dir = tests_path / "rule_formats" in
  let rule_ids (rules : Rule.rules) : string list =
    rules
    |> List_.map (fun (rule : Rule.t) -> Rule_ID.to_string (fst rule.Rule.id))
  in
  let test_skipped (file : string) ~(loaded : string list) ~(skipped : string)
      () : unit =
    let file = dir / file in
    match Parse_rule.parse_and_filter_invalid_rules file with
    | Error err ->
        failwith (spf "error %s while parsing %s" (Rule_error.show err) !!file)
    | Ok (rules, invalid_rules) -> (
        Alcotest.(check (list string))
          "the rules that load" loaded (rule_ids rules);
        match invalid_rules with
        | [ ((Rule_error.UnsupportedSupplyChainRule key, rule_id, _tok) as
             invalid_rule) ] ->
            Alcotest.(check string)
              "the skipped rule" skipped
              (Rule_ID.to_string rule_id);
            Alcotest.(check string)
              "the unsupported key" "r2c-internal-project-depends-on" key;
            (* the type the JSON errors carry *)
            Alcotest.(check string)
              "the reported error type" {|"Unsupported supply-chain rule"|}
              (Semgrep_output_v1_j.string_of_error_type
                 (E.error_of_invalid_rule invalid_rule).typ)
        | _ ->
            failwith (spf "expected one skipped supply-chain rule in %s" !!file))
  in
  Testo.categorize "Supply-chain rules"
    [
      t "a rule matching on dependencies is skipped"
        (test_skipped "depends_on_with_other_rule.yaml" ~loaded:[ "plain-rule" ]
           ~skipped:"depends-on-requests");
      t "a rule with only a dependency formula is skipped"
        (test_skipped "sca_version_no_space.yaml" ~loaded:[]
           ~skipped:"some-rule");
    ]

(* A 'pattern' in a rule whose own 'languages' is regex-only would be read
 * as a regex with no error, so it is rejected. The accepted cases, where a
 * language is in effect, are in tests/rules/metavar_pattern_lang_regex.yaml
 * and tests/rules/regex_rule_metavar_pattern_lang.yaml.
 *)
let regex_only_rules_tests () =
  let test_rejected (rule : string) () : unit =
    UTmp.with_temp_file ~contents:rule ~suffix:".yaml" (fun file ->
        match Parse_rule.parse file with
        | Error { Rule_error.kind = InvalidRule (InvalidOther _, _, _); _ } ->
            ()
        | Error err ->
            failwith
              (spf "unexpected error for a regex-only rule: %s"
                 (Rule_error.show err))
        | Ok _ -> failwith "the regex-only rule should have been rejected")
  in
  Testo.categorize "Regex-only rules"
    [
      t "a 'pattern' at the top level is rejected"
        (test_rejected
           {|
rules:
  - id: toplevel-regex-pattern
    languages: [regex]
    severity: INFO
    message: found
    pattern: secret
|});
      t "a 'pattern' nested without a language is rejected"
        (test_rejected
           {|
rules:
  - id: regex-rule-nested-nolang
    languages: [regex]
    severity: INFO
    message: found
    patterns:
      - pattern-regex: foo\((?P<X>.*)\)
      - metavariable-pattern:
          metavariable: $X
          pattern: secret
|});
    ]

let parsing_rules_with_atd_tests () =
  let dir = tests_path / "rules_v2" in
  let tests1 =
    Common2.glob (spf "%s/*.yaml" !!dir) @ Common2.glob (spf "%s/*.json" !!dir)
  in
  let dir = tests_path / "syntax_v2" in
  let tests2 =
    Common2.glob (spf "%s/*.yaml" !!dir) @ Common2.glob (spf "%s/*.json" !!dir)
  in
  Testo.categorize "Parsing rules with rule_schema_v2.atd"
    (tests1 @ tests2 |> Fpath_.of_strings
    |> List_.map (fun file ->
           t !!file (fun () ->
               Parse_rules_with_atd.parse_rules_v2 file |> ignore)))

(*****************************************************************************)
(* Tests *)
(*****************************************************************************)

let python_mapping_pattern_tests () =
  let case_patterns (file : Fpath.t) : AST_generic.pattern list =
    let ast = Parse_target.parse_and_resolve_name_strict Lang.Python file in
    let cases = ref [] in
    let visitor =
      object
        inherit [_] AST_generic.iter_no_id_info as super

        method! visit_case env case =
          (match case with
          | AST_generic.Case (_, pattern) -> cases := pattern :: !cases
          | _ -> ());
          super#visit_case env case
      end
    in
    visitor#visit_program () ast;
    List.rev !cases
  in
  (* The `p as name` expressions in a case pattern: an `as` pattern is an
   * expression where it sits in a class pattern or an `|` alternative. *)
  let let_patterns (pattern : AST_generic.pattern) : AST_generic.expr list =
    let found = ref [] in
    let visitor =
      object
        inherit [_] AST_generic.iter_no_id_info as super

        method! visit_expr env e =
          (match e.AST_generic.e with
          | AST_generic.LetPattern _ -> found := e :: !found
          | _ -> ());
          super#visit_expr env e
      end
    in
    visitor#visit_pattern () pattern;
    List.rev !found
  in
  Testo.categorize "Python mapping patterns"
    [
      t ~tags:(Test_tags.tags_of_lang Lang.Python)
        "a mapping pattern is a map pattern of all its entries" (fun () ->
          let file = tests_path_parsing / "python" / "match_mapping_keys.py" in
          let open AST_generic in
          let entries (pattern : pattern) : pattern list option =
            let map =
              match pattern with
              | PatTuple (_, [ map ], _) -> map
              | map -> map
            in
            Option.map
              (fun ((_, entries, _) : pattern list bracket) -> entries)
              (AST_generic_helpers.map_pattern_entries map)
          in
          match List_.map entries (case_patterns file) with
          | [ mixed; strings ] ->
              (match mixed with
              | Some
                  [
                    PatKeyVal
                      ( OtherPat
                          (("ExprToPattern", _), [ E { e = DotAccess _; _ } ]),
                        PatId (("found", _), _) );
                    PatKeyVal (PatLiteral (String _), PatId (("a", _), _));
                    PatKeyVal (PatLiteral (Int _), PatId (("one", _), _));
                  ] ->
                  ()
              | _ -> Alcotest.fail "an entry of the mixed-key mapping was lost");
              (match strings with
              | Some
                  [
                    PatKeyVal (PatLiteral (String _), PatId (("a", _), _));
                    PatKeyVal (PatLiteral (String _), PatId (("b", _), _));
                  ] ->
                  ()
              | _ -> Alcotest.fail "the string-key mapping is not a map pattern")
          | _ -> Alcotest.fail "expected two case patterns");
      t ~tags:(Test_tags.tags_of_lang Lang.Python)
        "an aliased mapping pattern in a class or `|` pattern keeps its entries"
        (fun () ->
          let file =
            tests_path_parsing / "python" / "match_nested_mapping_as.py"
          in
          (* Whether [e], exported to the v1 generic AST, is `{1: v} as inner`:
           * a map pattern whose entry binds `v` at the key 1, aliased to
           * `inner`. *)
          let is_aliased_numeric_map (e : AST_generic.expr) : bool =
            match AST_generic_to_v1.program [ AST_generic.exprstmt e ] with
            | [
             `ExprStmt
               ( `LetPattern
                   ( `OtherPat
                       ( ("MapPattern", _),
                         [
                           `P
                             (`PatKeyVal
                                ( `PatLiteral (`Int (Some 1L, _)),
                                  `PatId (("v", _), _) ));
                           `Tk _;
                         ] ),
                     `N (`Id (("inner", _), _)) ),
                 _ );
            ] ->
                true
            | _ -> false
          in
          Alcotest.(check (list (list bool)))
            "the `as` patterns of each case"
            [ [ true ]; [ true ]; [ true ]; [ true ]; [ true; true ] ]
            (case_patterns file
            |> List_.map (fun pattern ->
                List_.map is_aliased_numeric_map (let_patterns pattern))));
    ]


let destructuring_default_export_tests () =
  let parameter (statement : Ast_generic_v1_t.stmt) :
      Ast_generic_v1_t.parameter =
    match statement with
    | `DefStmt (_, `FuncDef { fparams = [ parameter ]; _ }) -> parameter
    | _ -> Alcotest.fail "expected a function with one parameter"
  in
  let rec token_count (name : string) (json : Yojson.Safe.t) : int =
    match json with
    | `List [ `String "OriginTok"; `Assoc fields ] -> (
        match List.assoc_opt "str" fields with
        | Some (`String value) when String.equal name value -> 1
        | _ -> 0)
    | `List values ->
        List.fold_left
          (fun (count : int) (value : Yojson.Safe.t) ->
            count + token_count name value)
          0 values
    | `Assoc fields ->
        List.fold_left
          (fun (count : int) ((key, value) : string * Yojson.Safe.t) ->
            if String.equal key "id_svalue" then count
            else count + token_count name value)
          0 fields
    | _ -> 0
  in
  let check_tokens (statement : Ast_generic_v1_t.stmt)
      (expected : (string * int) list) : unit =
    let json =
      Ast_generic_v1_j.string_of_parameter (parameter statement)
      |> Yojson.Safe.from_string
    in
    List.iter
      (fun ((name : string), (count : int)) ->
        Alcotest.(check int)
          ("retained token " ^ name) count (token_count name json))
      expected
  in
  (* A compact rendering of an exported binding pattern: a default appears
     as [pattern = name] when it is a name, as [pattern = name()] when it is a
     call of a name and as [pattern = ...] otherwise. The keys of a map
     pattern appear as ["name"] for a string and as [[name]] for a computed
     key. *)
  let rec pattern_shape (pattern : Ast_generic_v1_t.pattern) : string =
    match pattern with
    | `PatId ((name, _), _) -> name
    | `PatRecord (_, fields, _) ->
        let field
            ((key, pattern) :
              Ast_generic_v1_t.dotted_ident * Ast_generic_v1_t.pattern) =
          String.concat "." (List.map fst key) ^ ": " ^ pattern_shape pattern
        in
        "{" ^ String.concat ", " (List.map field fields) ^ "}"
    | `OtherPat (("MapPattern", _), entries) ->
        let entry (entry : Ast_generic_v1_t.any) : string option =
          match entry with
          | `P (`PatKeyVal (key, pattern)) ->
              Some (key_shape key ^ ": " ^ pattern_shape pattern)
          | `Tk _ -> None
          | _ -> Alcotest.fail "unexpected map pattern entry"
        in
        "{" ^ String.concat ", " (List.filter_map entry entries) ^ "}"
    | `PatList (_, elements, _) ->
        "[" ^ String.concat ", " (List.map pattern_shape elements) ^ "]"
    | `OtherPat (("ExprToPattern", _), [ `E (`LetPattern (pattern, default)) ])
      ->
        let default =
          match default with
          | `N (`Id ((name, _), _)) -> name
          | `Call (`N (`Id ((name, _), _)), _) -> name ^ "()"
          | _ -> "..."
        in
        pattern_shape pattern ^ " = " ^ default
    | `PatTyped (pattern, _) -> pattern_shape pattern ^ ": type"
    | _ -> Alcotest.fail "unexpected exported pattern"
  and key_shape (key : Ast_generic_v1_t.pattern) : string =
    match key with
    | `PatLiteral (`String (name, _)) -> "\"" ^ name ^ "\""
    | `OtherPat (("ExprToPattern", _), [ `E (`N (`Id ((name, _), _))) ]) ->
        "[" ^ name ^ "]"
    | _ -> Alcotest.fail "unexpected map pattern key"
  in
  let binding_pattern (statement : Ast_generic_v1_t.stmt) :
      Ast_generic_v1_t.pattern =
    match statement with
    | `DefStmt (_, `FuncDef { fparams = [ `ParamPattern pattern ]; _ })
    | `Try (_, _, [ (_, `CatchPattern pattern, _) ], _)
    | `For (_, `ForEach (pattern, _, _), _) ->
        pattern
    | _ -> Alcotest.fail "expected a parameter, catch or loop pattern"
  in
  (* One shape per statement of destructuring_defaults.js, in order: each
     form with a default is followed by the same form without one. *)
  let binding_form_shapes =
    [
      "{a: a} = fallback";
      "{a: a}";
      "{a: a = fallback}";
      "{a: a}";
      "{a: b = fallback}";
      "{a: b}";
      "{a: {b: b} = fallback}";
      "{a: {b: b}}";
      "[a = fallback, b]";
      "[a, b]";
      "[[a] = fallback]";
      "[[a]]";
      "{a: a = fallback}";
      "{a: a}";
      "[a = fallback]";
      "[a]";
      "{a: a = fallback}";
      "{a: a}";
      "[a = fallback]";
      "[a]";
      "{[key]: value = source()}";
      "{[key]: value}";
      "{\"a\": a, [key]: value = source()}";
      "{\"a\": a, [key]: value}";
      "{[key]: value = source()}";
      "{[key]: value}";
    ]
  in
  Testo.categorize "V1 AST export"
    [
      t ~tags:(Test_tags.tags_of_lang Lang.Ts)
        "destructuring parameter defaults" (fun () ->
          let file =
            tests_path / "patterns" / "ts" / "destructure_param_default.ts"
          in
          let ast = Parse_target.parse_and_resolve_name_strict Lang.Ts file in
          let exported = AST_generic_to_v1.program ast in
          match exported with
          | [
           with_default;
           without_default;
           with_callback;
           with_fields;
           with_nested;
           with_array;
           with_array_default;
          ] ->
              List.iter
                (fun ( (label : string),
                       (statement : Ast_generic_v1_t.stmt),
                       (expected : string) ) ->
                  match parameter statement with
                  | `ParamPattern pattern ->
                      Alcotest.(check string) label expected
                        (pattern_shape pattern)
                  | _ -> Alcotest.failf "%s: expected a pattern" label)
                [
                  ("parameter default", with_default, "{a: a, b: b} = ...");
                  ("no default", without_default, "{a: a, b: b}");
                ];
              (match parameter with_callback with
              | `ParamPattern
                  (`PatTyped
                    ( `OtherPat
                        ( ("ExprToPattern", _),
                          [ `E (`LetPattern (`PatRecord (_, fields, _), _)) ] ),
                      _ )) ->
                  Alcotest.(check int)
                    "retained bindings" 2 (List.length fields)
              | _ -> Alcotest.fail "default or outer type annotation was lost");
              check_tokens with_callback
                [ ("source", 1); ("sink", 1); ("local", 2) ];
              (match parameter with_fields with
              | `ParamPattern (`PatTyped (`PatRecord (_, fields, _), _)) ->
                  let bindings =
                    List.map
                      (fun (field :
                             Ast_generic_v1_t.dotted_ident
                             * Ast_generic_v1_t.pattern) ->
                        match field with
                        | ( [ (label, _) ],
                            `OtherPat
                              ( ("ExprToPattern", _),
                                [ `E (`LetPattern (`PatId ((name, _), _), _)) ]
                              ) ) ->
                            label ^ ":" ^ name
                        | _ -> Alcotest.fail "field default binding was lost")
                      fields
                  in
                  Alcotest.(check (list string))
                    "source keys and bindings" [ "a:renamed"; "b:b" ] bindings
              | _ -> Alcotest.fail "field defaults lost their record shape");
              check_tokens with_fields [ ("source", 1); ("seed", 1) ];
              (match parameter with_nested with
              | `ParamPattern
                  (`PatRecord
                    (_, [ ([ ("outer", _) ], `PatRecord (_, fields, _)) ], _))
                -> (
                  match fields with
                  | [
                   ( [ ("value", _) ],
                     `OtherPat
                       ( ("ExprToPattern", _),
                         [ `E (`LetPattern (`PatId (("value", _), _), _)) ] ) );
                   ([ ("marker", _) ], `PatId (("marker", _), _));
                  ] ->
                      ()
                  | _ -> Alcotest.fail "nested default or sibling was lost")
              | _ -> Alcotest.fail "nested record shape was lost");
              check_tokens with_nested [ ("helper", 1) ];
              (match parameter with_array with
              | `ParamPattern
                  (`PatList
                    ( _,
                      [ `PatId (("first", _), _); `PatId (("second", _), _) ],
                      _ )) ->
                  ()
              | _ -> Alcotest.fail "ordinary array pattern changed shape");
              (match parameter with_array_default with
              | `ParamPattern
                  (`PatList
                    ( _,
                      [
                        `OtherPat
                          ( ("ExprToPattern", _),
                            [ `E (`LetPattern (`PatId (("first", _), _), _)) ]
                          );
                        `PatId (("second", _), _);
                      ],
                      _ )) ->
                  ()
              | _ -> Alcotest.fail "array default or sibling was lost");
              check_tokens with_array_default [ ("helper", 1) ]
          | _ -> Alcotest.fail "expected seven function declarations");
      t ~tags:(Test_tags.tags_of_lang Lang.Js)
        "destructuring defaults in every binding form" (fun () ->
          let file = tests_path_parsing / "js" / "destructuring_defaults.js" in
          [ Lang.Js; Lang.Ts ]
          |> List.iter (fun (lang : Lang.t) ->
                 let ast = Parse_target.parse_and_resolve_name_strict lang file in
                 Alcotest.(check (list string))
                   (Lang.to_string lang ^ " exported shapes")
                   binding_form_shapes
                   (AST_generic_to_v1.program ast
                   |> List.map (fun (statement : Ast_generic_v1_t.stmt) ->
                          pattern_shape (binding_pattern statement)))));
      t ~tags:(Test_tags.tags_of_lang Lang.Ts)
        "symbolic values are not copied into references" (fun () ->
          let file = tests_path_parsing / "ts" / "const_object_references.ts" in
          let ast = Parse_target.parse_and_resolve_name_strict Lang.Ts file in
          let symbolic_references = ref 0 in
          let visitor =
            object
              inherit [_] AST_generic.iter_no_id_info as super

              method! visit_expr env e =
                (match e.e with
                | N (Id (_, { id_svalue = { contents = Some (Sym _) }; _ })) ->
                    incr symbolic_references
                | _ -> ());
                super#visit_expr env e
            end
          in
          visitor#visit_program () ast;
          Alcotest.(check bool)
            "references hold the object as a symbolic value" true
            (!symbolic_references > 0);
          let json =
            Ast_generic_v1_j.string_of_program (AST_generic_to_v1.program ast)
          in
          let occurrences sub =
            let n = String.length sub in
            let rec count i acc =
              if i + n > String.length json then acc
              else count (i + 1) (if String.sub json i n = sub then acc + 1 else acc)
            in
            count 0 0
          in
          Alcotest.(check int) "exported symbolic values" 0 (occurrences "[\"Sym\"");
          Alcotest.(check bool)
            "literal values are still exported" true
            (occurrences "[\"Lit\"" > 0));
    ]

let make_tests langs_with_tolerance =
  List_.flatten
    [
      lang_parsing_tests langs_with_tolerance;
      python_mapping_pattern_tests ();
      destructuring_default_export_tests ();
      parsing_error_tests ();
      parsing_rules_tests ();
      supply_chain_rules_tests ();
      regex_only_rules_tests ();
      parsing_rules_with_atd_tests ();
    ]

let langs_with_error_tolerance =
  [
    (* languages with only a tree-sitter parser *)
    (Lang.Apex, Strict);
    (Lang.Bash, Strict);
    (Lang.Elixir, Strict);
    (Lang.Csharp, Strict);
    (Lang.Crystal, Strict);
    (Lang.Dockerfile, Strict);
    (Lang.Lua, Strict);
    (Lang.Lua, Todo);
    (Lang.Move_on_aptos, Strict);
    (Lang.Circom, Strict);
    (Lang.Rust, Strict);
    (Lang.Cairo, Strict);
    (Lang.Swift, Strict);
    (Lang.Kotlin, Strict);
    (Lang.Hack, Strict);
    (Lang.Html, Strict);
    (Lang.Xml, Strict);
    (Lang.R, Strict);
    (Lang.Solidity, Strict);
    (Lang.Julia, Strict);
    (Lang.Jsonnet, Strict);
    (Lang.Dart, Strict);
    (Lang.Json, Strict);
    (* TODO: Move_on_sui has non-.move files in its test dir (TODO/) *)
    (* (Lang.Move_on_sui, Strict); *)
    (Lang.Ql, Strict);
    (* here we have both a Pfff and tree-sitter parser *)
    (Lang.Java, Strict);
    (Lang.Go, Strict);
    (Lang.Ruby, Strict);
    (Lang.Js, Strict);
    (Lang.Ts, Strict);
    (Lang.Python, Strict);
    (Lang.C, Strict);
    (Lang.Cpp, Strict);
    (Lang.Php, Strict);
    (Lang.Ocaml, Strict);
    (* recursive descent parser *)
    (Lang.Scala, Strict);
    (Lang.Clojure, Strict);
    (Lang.Protobuf, Strict);
    (Lang.Protobuf, Todo);
    (Lang.Promql, Strict);
    (Lang.Terraform, Strict);
    (* a few parsing tests where we expect some partials
     * See cpp/parsing_partial/
     *)
    (Lang.Cpp, Partial_parsing);
    (* a few parsing tests where we rely on "missing tokens" being
       inserted by tree-sitter.
       See cpp/parsing_missing/
    *)
    (Lang.C, Missing_tokens);
    (Lang.Cpp, Missing_tokens);
  ]

let tests () = make_tests langs_with_error_tolerance
