import { Link } from "react-router-dom";
import { euros, fundingTotals } from "@/lib/tournamentFunding";
import type { TournamentFunding } from "@/lib/tournaments";

export function TournamentFundingLink({ funding }: { funding: TournamentFunding }) {
  const { pledged, shortfall } = fundingTotals(funding);

  return (
    <div className="grid gap-3 bg-surface-raised p-4">
      <div>
        <p className="text-xs tracking-[0.1em] text-label uppercase">Prize pool</p>
        <p className="mt-1 text-[32px] leading-none font-extrabold tabular-nums">
          {euros(pledged)} <span className="text-lg text-ink/60">/ {euros(funding.goal)}</span>
        </p>
        <p className="mt-1 text-sm text-ink/70">
          {shortfall > 0 ? `${euros(shortfall)} more to run the tourney` : "Tourney minimum reached"}
        </p>
      </div>
      <Link to="/donate" className="w-fit font-extrabold text-label hover:underline">
        Donate →
      </Link>
    </div>
  );
}
