"""What a Claude request should cost, worked out before anything is sent.

The size of the request comes from the text that would really be sent. Turning
characters into tokens, and guessing how long the answer will be, starts from a
general figure and then learns from the account's own finished requests, because
Claude reports the exact token counts afterwards.
"""
from __future__ import annotations

import json

from sqlalchemy.orm import Session

from . import models

CHARS_PER_TOKEN = 3.3  # English text on current Claude models; used until there's history
RECENT = 10  # finished requests to learn from
ENOUGH = 3  # finished requests needed before an average replaces the general figure


def chars(params: dict) -> int:
    """Characters of text in a request."""
    n = len(params.get("system") or "") + sum(len(m["content"]) for m in params["messages"])
    fmt = (params.get("output_config") or {}).get("format")
    return n + (len(json.dumps(fmt)) if fmt else 0)


class Estimator:
    """Estimates for one account. Make one per web request; it remembers what it looked up."""

    def __init__(self, user: models.User, db: Session):
        self.user, self.db = user, db
        self._rate = None
        self._out = {}

    def _done(self):
        J = models.SummaryJob
        return self.db.query(J).filter(J.owner_id == self.user.id, J.status == "done", J.output_tokens > 0) \
            .order_by(J.created_at.desc())

    def chars_per_token(self) -> float:
        if self._rate is None:
            # Short requests are mostly fixed overhead, so they'd skew the figure.
            jobs = self._done().filter(models.SummaryJob.input_chars >= 5000, models.SummaryJob.input_tokens > 0) \
                .limit(RECENT).all()
            self._rate = CHARS_PER_TOKEN
            if jobs:
                real = sum(j.input_chars for j in jobs) / sum(j.input_tokens for j in jobs)
                self._rate = min(6.0, max(1.5, real))
        return self._rate

    def tokens(self, n_chars: int) -> int:
        return round(n_chars / self.chars_per_token())

    def output(self, kind: str, default: int) -> int:
        """Tokens Claude writes back for this kind of request, thinking included."""
        if kind not in self._out:
            J = models.SummaryJob
            q = self._done()
            if kind == "study_guide":
                q = q.filter(J.study_guide_id.isnot(None))
            else:
                q = q.filter(J.study_guide_id.is_(None), J.kind == kind)
            got = [j.output_tokens for j in q.limit(RECENT)]
            self._out[kind] = round(sum(got) / len(got)) if len(got) >= ENOUGH else default
        return self._out[kind]
