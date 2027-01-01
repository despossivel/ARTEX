package agent

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"testing"

	actool "github.com/Autumn-27/norma/tool"
)

// capCatalog: the five essentials plus a relevant fixture and filler up to n.
func capCatalog(n int) []actool.CoreTool {
	tools := []actool.CoreTool{
		ragTool("Bash", "Run a shell command"),
		ragTool("Read", "Read a file"),
		ragTool("report_finding", "Persist a confirmed finding"),
		ragTool("ask_operator", "Ask the human operator"),
		ragTool("Skill", "Load a skill"),
		ragTool("sqli_probe", "Probe web parameters for SQL injection", "url", "param"),
	}
	for i := len(tools); i < n; i++ {
		tools = append(tools, ragTool(fmt.Sprintf("filler_%02d", i), "Unrelated helper"))
	}
	return tools
}

func visibleAfter(tools []actool.CoreTool, def DeferredInfo) []string {
	deferred := map[string]bool{}
	for _, n := range def.Deferred {
		deferred[n] = true
	}
	var out []string
	for _, t := range tools {
		if !deferred[t.Name()] {
			out = append(out, t.Name())
		}
	}
	return out
}

const capQuery = "Find SQL injection in the web login form"

func TestToolCapDefersOverflowWithinBudget(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "13")
	tools := capCatalog(25)
	var def DeferredInfo
	ctx := WithToolQuery(context.Background(), capQuery)
	capToolsPerRequest(ctx, "worker", tools, &def, bm25Score)

	vis := visibleAfter(tools, def)
	if len(vis) > 13 {
		t.Fatalf("visible after cap = %d (%v), want <= 13", len(vis), vis)
	}
	if len(def.Deferred) == 0 {
		t.Fatal("nothing deferred, want the overflow deferred")
	}
	// Essentials are never capped out.
	for _, name := range []string{"Bash", "Read", "report_finding", "ask_operator", "Skill"} {
		if !slices.Contains(vis, name) {
			t.Fatalf("essential %q was deferred; visible=%v", name, vis)
		}
	}
	// The intent-relevant tool beats filler for the remaining slots.
	if !slices.Contains(vis, "sqli_probe") {
		t.Fatalf("sqli_probe was deferred despite the SQLi query; visible=%v", vis)
	}
	// Unlock set (when present) learns the deferred names so they stay callable.
	if def.BuiltinNote == "" {
		t.Fatal("BuiltinNote empty; the model would not know to load deferred tools")
	}
}

func TestToolCapKeepsOperatorTools(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "13")
	tools := append(capCatalog(25), OperatorTool(ragTool("op_custom", "Unrelated operator helper")))
	var def DeferredInfo
	capToolsPerRequest(context.Background(), "worker", tools, &def, bm25Score)
	if slices.Contains(def.Deferred, "op_custom") {
		t.Fatalf("operator tool was deferred; deferred=%v", def.Deferred)
	}
}

func TestToolCapOffByDefault(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "")
	t.Setenv(toolRAGEnv, "")
	tools := capCatalog(40)
	var def DeferredInfo
	capToolsPerRequest(context.Background(), "worker", tools, &def, bm25Score)
	if len(def.Deferred) != 0 {
		t.Fatalf("cap deferred %v while disabled, want nothing", def.Deferred)
	}
}

func TestToolCapEnabledByToolRAG(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "")
	t.Setenv(toolRAGEnv, "1")
	tools := capCatalog(25)
	var def DeferredInfo
	capToolsPerRequest(WithToolQuery(context.Background(), capQuery), "worker", tools, &def, bm25Score)
	if len(def.Deferred) == 0 {
		t.Fatal("ARTEX_TOOL_RAG=1 should enable the cap (default 13), but nothing was deferred")
	}
	if n := len(visibleAfter(tools, def)); n > 13 {
		t.Fatalf("visible=%d, want <=13", n)
	}
}

func TestToolCapWithinBudgetDefersNothing(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "13")
	tools := capCatalog(10) // already under the cap
	var def DeferredInfo
	capToolsPerRequest(context.Background(), "worker", tools, &def, bm25Score)
	if len(def.Deferred) != 0 {
		t.Fatalf("deferred %v for a catalog under the cap, want nothing", def.Deferred)
	}
}

func TestToolCapFailsOpenOnScorerError(t *testing.T) {
	t.Setenv(toolCapMaxEnv, "13")
	tools := capCatalog(25)
	var def DeferredInfo
	boom := func(string, []actool.CoreTool) ([]float64, error) { return nil, errors.New("boom") }
	capToolsPerRequest(context.Background(), "worker", tools, &def, boom)
	if len(def.Deferred) != 0 {
		t.Fatalf("deferred %v on scorer error, want fail-open (nothing)", def.Deferred)
	}
}
