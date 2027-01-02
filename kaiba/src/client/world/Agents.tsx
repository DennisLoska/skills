import Bot from "lucide-solid/icons/bot";
import { createMemo, Index, Show } from "solid-js";
import type { WorldAgents } from "../../shared/contracts.ts";
import { ProviderIcon } from "../lib/provider-icon.tsx";
import { Card, TILE } from "./Card.tsx";
import { agentsTotal, providerName } from "./order.ts";

/** How many agents of each provider run. An unknown count is said, and is in no sum. */
export function Agents(props: { agents: readonly WorldAgents[] }) {
  const total = createMemo(() => agentsTotal(props.agents));
  return (
    <Card
      title="Running agents"
      part="agents"
      icon={Bot}
      aside={
        <Show when={total().running !== null} fallback="Unknown">
          <span class="font-medium text-foreground">{total().running || "None"}</span> running
        </Show>
      }
    >
      <ul class="grid grid-cols-[repeat(auto-fit,minmax(4rem,1fr))] gap-1.5">
        <Index each={props.agents}>{(agent) => <Provider agent={agent()} />}</Index>
      </ul>
      <Show when={total().running !== null && total().unknown.length > 0}>
        <p class="mt-1.5 text-xs text-muted-foreground">
          The total leaves out {total().unknown.join(" and ")}.
        </p>
      </Show>
    </Card>
  );
}

/** The logo of a provider and its count. Its name is the tooltip, and what a screen reader says. */
function Provider(props: { agent: WorldAgents }) {
  const words = () => {
    const { provider, running } = props.agent;
    const count = running === null ? "unknown" : running === 0 ? "none running" : `${running} running`;
    return `${providerName(provider)}: ${count}`;
  };
  return (
    <li
      data-agent={props.agent.provider}
      data-idle={props.agent.running ? undefined : ""}
      title={words()}
      class={`flex h-9 items-center justify-center gap-2 ${TILE}`}
    >
      <ProviderIcon
        provider={props.agent.provider}
        size={18}
        decorative
        class={props.agent.running ? "" : "opacity-55 grayscale"}
      />
      <span
        aria-hidden="true"
        class={`text-base leading-none tabular-nums ${props.agent.running ? "font-semibold" : "text-muted-foreground"}`}
      >
        {props.agent.running ?? "?"}
      </span>
      <span class="sr-only">{words()}</span>
    </li>
  );
}
