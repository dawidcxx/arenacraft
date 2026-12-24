import type { ReactNode } from "react";
import { Link } from "react-router-dom";
import { TournamentFundingLink } from "@/components/sections/TournamentFundingLink";
import { useCountdown, useNow } from "@/hooks/useCountdown";
import { cn } from "@/lib/cn";
import { formatCountdown } from "@/lib/countdown";
import { fundingTotals } from "@/lib/tournamentFunding";
import { nextTournament, type Tournament } from "@/lib/tournaments";

export function TournamentBanner() {
  const tournament = nextTournament();

  // Expired tourneys disappear with the upcoming list; no banner until the next one is dated.
  if (tournament === undefined) return null;

  return <NextTournamentBanner tournament={tournament} />;
}

function NextTournamentBanner({ tournament }: { tournament: Tournament }) {
  const now = useNow();
  const pending = tournament.funding !== undefined && fundingTotals(tournament.funding).shortfall > 0;
  const live = now >= tournament.startsAt.getTime();
  const countdown = useCountdown(live ? tournament.endsAt : tournament.startsAt);

  return (
    <section aria-labelledby="next-tourney-title" className="border-b-2 border-divider bg-surface">
      <div className="grid md:grid-cols-[1.45fr_1fr]">
        <div className="border-b-2 border-divider px-4 py-6 md:border-r-2 md:border-b-0">
          <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs font-bold tracking-[0.1em] uppercase">
            <span className="bg-accent px-2 py-0.5 text-white">Next tourney</span>
            <span className="text-label">#{String(tournament.number).padStart(2, "0")}</span>
          </div>

          <h2
            id="next-tourney-title"
            className="mt-4 max-w-[760px] text-[clamp(3.25rem,8.5vw,6.5rem)] leading-[0.86] font-extrabold tracking-[-0.05em] text-balance"
          >
            {tournament.title}
          </h2>

          {tournament.description !== undefined && (
            <p className="mt-4 max-w-[560px] text-[17px] leading-[1.5] text-ink/75">
              {tournament.description}
            </p>
          )}

          <dl className="mt-6 grid gap-x-6 gap-y-4 border-t-2 border-divider pt-4 sm:grid-cols-2">
            <Fact term="When">{tournament.date}</Fact>
            <Fact term="Format">{tournament.format}</Fact>
          </dl>
        </div>

        <div className="grid content-start">
          {tournament.funding !== undefined ? (
            <TournamentFundingLink funding={tournament.funding} />
          ) : (
            <div className="grid">
              {tournament.prizes.map((prize, index) => (
                <div
                  key={prize.amount}
                  className={cn(
                    "px-4 py-4",
                    index < tournament.prizes.length - 1 && "border-b-2 border-divider",
                    prize.highlight ? "bg-accent text-white" : "bg-surface-raised",
                  )}
                >
                  <div className="text-[clamp(2.75rem,6vw,4.25rem)] leading-[0.9] font-extrabold tracking-[-0.04em] tabular-nums">
                    {prize.amount}
                  </div>
                  <p
                    className={cn(
                      "mt-1.5 text-sm leading-[1.4]",
                      prize.highlight ? "text-white/85" : "text-ink/65",
                    )}
                  >
                    {prize.description}
                  </p>
                </div>
              ))}
            </div>
          )}

          {tournament.payout !== undefined && (
            <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 border-b-2 border-divider px-4 py-3">
              <span className="text-xs tracking-[0.1em] text-label uppercase">Payout</span>
              <span className="text-sm font-extrabold">{tournament.payout}</span>
            </div>
          )}

          <div className="flex flex-wrap items-end justify-between gap-4 px-4 py-4">
            {!pending && (
              <div>
                <p className="text-xs tracking-[0.1em] text-label uppercase">
                  {live ? "Ends in" : "Starts in"}
                </p>
                <p className="text-[28px] leading-none font-extrabold tracking-[-0.02em] tabular-nums">
                  {formatCountdown(countdown)}
                </p>
              </div>
            )}
            <Link
              to="/tournaments"
              className="inline-flex items-center bg-accent px-3.5 py-2 text-sm font-extrabold text-white transition-[filter] hover:brightness-110"
            >
              Tournament details →
            </Link>
          </div>
        </div>
      </div>

      {tournament.notes !== undefined && tournament.notes.length > 0 && (
        <ul className="grid border-t-2 border-divider sm:grid-cols-2">
          {tournament.notes.map((note) => (
            <li
              key={note}
              className="flex items-center gap-3 border-b-2 border-divider px-4 py-3 text-sm font-bold last:border-b-0 sm:border-r-2 sm:border-b-0 sm:last:border-r-0"
            >
              <span className="size-2 shrink-0 bg-accent" aria-hidden="true" />
              {note}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Fact({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div className="grid gap-1">
      <dt className="text-xs tracking-[0.1em] text-label uppercase">{term}</dt>
      <dd className="text-[17px] leading-[1.35] font-extrabold">{children}</dd>
    </div>
  );
}
