import { euros } from "@/lib/tournamentFunding";
import type { TournamentFunding } from "@/lib/tournaments";

export function TournamentFundingProgress({
  funding: { minimum, goal, cap },
  pledged,
}: {
  funding: TournamentFunding;
  pledged: number;
}) {
  const progress = Math.min(pledged, cap);

  return (
    <div className="relative mt-3 mb-4">
      <div
        role="progressbar"
        aria-label="Tournament fundraising"
        aria-valuenow={progress}
        aria-valuemax={cap}
        aria-valuetext={`${euros(pledged)} pledged, ${euros(cap)} tournament cap`}
        className="h-4 bg-surface-raised ring-1 ring-divider"
      >
        <div className="h-full bg-accent" style={{ width: `${(progress / cap) * 100}%` }} />
      </div>
      <span className="absolute -inset-y-1 w-0.5 bg-ink" style={{ left: `${(minimum / cap) * 100}%` }}>
        <span className="absolute top-full left-1/2 mt-1 -translate-x-1/2 text-xs font-bold whitespace-nowrap text-label">
          {euros(minimum)} minimum
        </span>
      </span>
      <span className="absolute -inset-y-1 w-0.5 bg-ink" style={{ left: `${(goal / cap) * 100}%` }}>
        <span className="absolute top-full left-1/2 mt-1 -translate-x-1/2 text-xs font-bold whitespace-nowrap text-label">
          {euros(goal)} goal
        </span>
      </span>
      <span className="absolute -inset-y-1 right-0 w-0.5 bg-ink">
        <span className="absolute top-full right-0 mt-1 text-xs font-bold whitespace-nowrap text-label">
          {euros(cap)} cap
        </span>
      </span>
    </div>
  );
}
