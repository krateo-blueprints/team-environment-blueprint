// crdgen-check generates the CRD core-provider would generate from a chart's values.schema.json, with core-provider's
// own generator (plumbing crdgen), and fails where core-provider would not give the CompositionDefinition a CRD, or
// would serve one that enforces less than the schema states.
//
//	go run . -schema ../../helm/team-environment/values.schema.json -kind TeamEnvironment [-allow allow.txt]
//
// It fails on: a generation error (a CRD default that does not satisfy its own field's schema, a CEL rule the
// apiserver refuses ...), and on every warning that says the CRD is not the schema (ConstraintDropped,
// StructureLoosened, AcceptanceNarrowed, DefaultDropped, DefaultContradictsSchema) unless it is allow-listed. The
// other warnings (ParentDefaulted, ConventionConflict) are printed.
// allow.txt: one entry per line, "<path>|<reason>"; a line without a reason is refused, a blank line or # is ignored.
package main

import (
	"bufio"
	"flag"
	"fmt"
	"os"
	"strings"

	"github.com/krateo-platformops/plumbing/crdgen"
)

func main() {
	schema := flag.String("schema", "", "path to values.schema.json")
	kind := flag.String("kind", "", "the Kind core-provider serves")
	version := flag.String("version", "v0-0-1", "the served version")
	allowFile := flag.String("allow", "", "allow-list of ConstraintDropped paths, each with a reason")
	minRules := flag.Int("min-rules", 0, "fail if the generated CRD carries fewer CEL rules (x-kubernetes-validations) than this: a rule the schema states must survive generation")
	flag.Parse()
	if *schema == "" || *kind == "" {
		fmt.Fprintln(os.Stderr, "usage: crdgen-check -schema values.schema.json -kind Kind [-allow allow.txt]")
		os.Exit(2)
	}
	raw, err := os.ReadFile(*schema)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	allow, err := readAllow(*allowFile)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}

	crd, warnings, err := crdgen.GenerateWithDiagnostics(crdgen.Options{
		Group:      "composition.krateo.io",
		Version:    *version,
		Kind:       *kind,
		SpecSchema: raw,
		Managed:    true,
	})
	if err != nil {
		fmt.Fprintf(os.Stderr, "::error::crdgen refused the schema, so the CompositionDefinition would get no CRD: %v\n", err)
		os.Exit(1)
	}
	if len(crd) == 0 {
		fmt.Fprintln(os.Stderr, "::error::crdgen returned an empty CRD")
		os.Exit(1)
	}

	failed := 0
	rules := strings.Count(string(crd), "rule:")
	fmt.Printf("CEL rules in the generated CRD: %d\n", rules)
	if rules < *minRules {
		fmt.Printf("::error::the CRD carries %d CEL rule(s), expected at least %d: a rule of the schema did not survive generation\n", rules, *minRules)
		failed++
	}
	for _, w := range warnings {
		if failing[w.Kind] {
			if reason, ok := allow[w.Path]; ok {
				fmt.Printf("allowed %s at %q: %s (reason: %s)\n", w.Kind, w.Path, w.Message, reason)
				continue
			}
			fmt.Printf("::error::%s at %q: %s\n", w.Kind, w.Path, w.Message)
			failed++
			continue
		}
		fmt.Printf("warning %s at %q: %s\n", w.Kind, w.Path, w.Message)
	}
	fmt.Printf("crdgen: %d bytes of CRD for %s %s, %d warning(s), %d failing warning(s) not allowed\n", len(crd), *kind, *version, len(warnings), failed)
	if failed > 0 {
		os.Exit(1)
	}
}

// failing are the warnings that mean the served CRD enforces, accepts or defaults something other than the schema.
var failing = map[crdgen.WarningKind]bool{
	crdgen.KindConstraintDropped:        true,
	crdgen.KindStructureLoosened:        true,
	crdgen.KindAcceptanceNarrowed:       true,
	crdgen.KindDefaultDropped:           true,
	crdgen.KindDefaultContradictsSchema: true,
}

func readAllow(path string) (map[string]string, error) {
	out := map[string]string{}
	if path == "" {
		return out, nil
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for n := 1; sc.Scan(); n++ {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		p, reason, ok := strings.Cut(line, "|")
		if !ok || strings.TrimSpace(reason) == "" {
			return nil, fmt.Errorf("%s:%d: an allow-list entry needs a reason: <path>|<reason>", path, n)
		}
		out[strings.TrimSpace(p)] = strings.TrimSpace(reason)
	}
	return out, sc.Err()
}
