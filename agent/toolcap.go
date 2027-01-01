package agent

import (
	"context"
	"log/slog"
	"os"
	"slices"
	"strconv"
	"strings"

	actool "github.com/Autumn-27/norma/tool"
)

// Per-request HARD CAP on the number of tools whose schema is sent in one LLM
// request. When ARTEX routes its model through a Claude Code OAuth subscription
// (the Decepticon LiteLLM gateway / ARTEX_LLM_*), Anthropic accepts the request
// as first-party only while it carries at most 13 tools; a request with 14+ tools
// is rejected ("Third-party apps now draw from your extra usage"). ARTEX's
// execution agents bind far more than that, so every call failed.
//
// This runs in AugmentTools, AFTER the existing projection/built-in deferral, and
// only ever DEFERS overflow through the same DeferredInfo wiring deferBuiltinTools
// uses: the tools stay in the agent's registry and remain reachable via
// SearchExtraTools / ExecuteExtraTool — nothing is removed from the agent, only
// withheld from a given turn's request. Off by default; enabled by ARTEX_TOOL_MAX
// (>0) or ARTEX_TOOL_RAG, so upstream behaviour is unchanged until opted in.
const (
	toolCapMaxEnv        = "ARTEX_TOOL_MAX" // hard cap on tools per request; default toolCapHardCap
	toolCapHardCap       = 13               // Anthropic Claude Code OAuth first-party ceiling (14+ => extra-usage 400)
	toolCapAccessReserve = 2                // slots the harness's SearchExtraTools + ExecuteExtraTool occupy once anything is deferred
)

// toolCapEssential: the only tools kept UNCONDITIONALLY (when bound), never ranked
// and never capped out. Deliberately tiny — every name here spends one slot of the
// budget on every agent that binds it, so it holds only tools an agent almost
// always needs regardless of the current intent. Everything else is rankable and
// may be deferred when the catalogue overflows the cap.
var toolCapEssential = map[string]bool{
	"Bash":           true, // run commands — near-universal for execution agents
	"Read":           true, // read files — near-universal for execution agents
	"report_finding": true, // persist a confirmed finding — the point of a pentest
	"ask_operator":   true, // human-in-the-loop escape hatch
	"Skill":          true, // the skill meta-tool gates skill unlocks
}

// toolCapEnabled reports whether the per-request hard cap is active. It is off
// unless the operator sets ARTEX_TOOL_MAX (>0) or enables ARTEX_TOOL_RAG.
func toolCapEnabled() bool {
	if n, err := strconv.Atoi(strings.TrimSpace(os.Getenv(toolCapMaxEnv))); err == nil && n > 0 {
		return true
	}
	return toolRAGEnabled()
}

// toolCapMax is the configured ceiling (ARTEX_TOOL_MAX, default toolCapHardCap).
func toolCapMax() int {
	if n, err := strconv.Atoi(strings.TrimSpace(os.Getenv(toolCapMaxEnv))); err == nil && n > 0 {
		return n
	}
	return toolCapHardCap
}

// capToolsPerRequest enforces the ceiling on agentKey's visible tools. It keeps
// the essential set plus the tools most relevant to the current intent (query
// from WithToolQuery), and defers the overflow via def — accounting for tools the
// caller already deferred (e.g. deferBuiltinTools) and for the two deferred-access
// tools the harness adds once anything is deferred. Fail-open: on a scorer error
// it defers nothing rather than risk a broken run.
func capToolsPerRequest(ctx context.Context, agentKey string, tools []actool.CoreTool, def *DeferredInfo, score ToolScorer) {
	if !toolCapEnabled() || def == nil {
		return
	}
	max := toolCapMax()
	already := make(map[string]bool, len(def.Deferred))
	for _, n := range def.Deferred {
		already[n] = true
	}
	// Visible = tools whose schema would be sent (not already deferred).
	var visible []actool.CoreTool
	for _, t := range tools {
		if !already[t.Name()] {
			visible = append(visible, t)
		}
	}
	if len(visible) <= max {
		return // already within budget, even before reserving access slots
	}
	budget := max - toolCapAccessReserve // room left once the access tools are present
	if budget < 1 {
		budget = 1
	}
	// Essentials (+ operator tools) are kept unconditionally; the rest compete.
	keep := map[string]bool{}
	for n := range toolCapEssential {
		keep[n] = true
	}
	for _, t := range tools {
		if _, ok := t.(*operatorTool); ok {
			keep[t.Name()] = true
		}
	}
	var cands []actool.CoreTool
	essentialN := 0
	for _, t := range visible {
		if keep[t.Name()] {
			essentialN++
		} else {
			cands = append(cands, t)
		}
	}
	query, _ := ctx.Value(toolQueryKey{}).(string)
	ranked, err := rankTools(query, cands, score)
	if err != nil {
		slog.Warn("[tool-cap] scoring failed, deferring nothing", "agent", agentKey, "visible", len(visible), "err", err)
		return
	}
	selBudget := budget - essentialN
	if selBudget < 0 {
		selBudget = 0
	}
	keptSet := make(map[string]bool, budget)
	for n := range keep {
		keptSet[n] = true
	}
	for i := 0; i < len(ranked) && i < selBudget; i++ {
		keptSet[ranked[i].Name()] = true
	}
	var extra []string
	for _, t := range visible {
		if !keptSet[t.Name()] {
			extra = append(extra, t.Name())
		}
	}
	if len(extra) == 0 {
		return
	}
	def.Deferred = slices.Concat(def.Deferred, extra)
	def.GlobalNames = slices.Concat(def.GlobalNames, extra)
	slices.Sort(def.Deferred)
	slices.Sort(def.GlobalNames)
	if def.Unlock != nil { // without a set, Norma unlocks every deferred tool
		def.Unlock.Add(extra...)
	}
	if def.BuiltinNote == "" {
		def.BuiltinNote = deferredBuiltinNote
	}
	slog.Info("[tool-cap] deferring overflow", "agent", agentKey, "visible_before", len(visible), "deferred", len(extra), "max", max)
}
