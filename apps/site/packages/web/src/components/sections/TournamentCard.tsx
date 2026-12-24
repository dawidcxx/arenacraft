import type { ReactNode } from "react";
import { Tag } from "@/components/Tag";
import { TournamentFundingLink } from "@/components/sections/TournamentFundingLink";
import { useCountdown } from "@/hooks/useCountdown";
import { cn } from "@/lib/cn";
import { formatCountdown } from "@/lib/countdown";
import { fundingTotals } from "@/lib/tournamentFunding";
import { type Tournament, tournamentStatus } from "@/lib/tournaments";

export function TournamentCard({ tournament }: { tournament: Tournament }) {
  const status = tournamentStatus(tournament);
  const pending = tournament.funding !== undefined && fundingTotals(tournament.funding).shortfall > 0;

  return (
    <article className="grid content-start gap-3 border-b-2 border-divider px-4 py-6 md:border-r-2 md:border-b-0 md:last:border-r-0">
      <div className="flex items-start justify-between gap-2">
        <p className="text-xs tracking-[0.1em] text-label uppercase">
          Tourney #{tournament.number}
        </p>
        <Tag tone={status === "finished" ? "neutral" : "outline"}>
          {status === "finished" ? "Finished" : pending ? "Pending funding" : "Upcoming"}
        </Tag>
      </div>

      <h2 className="text-[32px] leading-none font-extrabold tracking-[-0.03em] md:text-[48px]">
        {tournament.title}
      </h2>

      {tournament.description !== undefined && (
        <p className="text-base leading-[1.55]">{tournament.description}</p>
      )}

      <dl className="border-t-2 border-divider">
        <DetailRow term="Date">{tournament.date}</DetailRow>
        <DetailRow term="Format">{tournament.format}</DetailRow>
        {tournament.payout !== undefined && (
          <DetailRow term="Payout">{tournament.payout}</DetailRow>
        )}
        {tournament.notes !== undefined && tournament.notes.length > 0 && (
          <DetailRow term="Notes">
            <ul className="grid gap-1">
              {tournament.notes.map((note) => (
                <li key={note}>{note}</li>
              ))}
            </ul>
          </DetailRow>
        )}
        {!pending && (
          <DetailRow term="Starts in">
            {status === "finished" ? "Finished" : <StartsInCountdown startsAt={tournament.startsAt} />}
          </DetailRow>
        )}
      </dl>

      {tournament.funding !== undefined ? (
        <TournamentFundingLink funding={tournament.funding} />
      ) : (
        <div className="grid border-2 border-divider md:grid-cols-2">
          {tournament.prizes.map((prize) => (
            <div
              key={prize.amount}
              className={cn(
                "p-3",
                prize.highlight &&
                  "border-b-2 border-white bg-accent text-white md:border-r-2 md:border-b-0",
              )}
            >
              <div className="text-[40px] leading-none font-extrabold tracking-[-0.03em]">
                {prize.amount}
              </div>
              <div className="text-sm leading-[1.4]">{prize.description}</div>
            </div>
          ))}
        </div>
      )}
    </article>
  );
}

function DetailRow({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-[110px_1fr] gap-2 border-b border-divider py-3 last:border-b-0">
      <dt className="pt-[3px] text-xs leading-[1.55] tracking-[0.08em] uppercase">{term}</dt>
      <dd className="text-[15px] leading-[1.55] font-bold">{children}</dd>
    </div>
  );
}

function StartsInCountdown({ startsAt }: { startsAt: Date }) {
  const countdown = useCountdown(startsAt);
  return <>{formatCountdown(countdown)}</>;
}
