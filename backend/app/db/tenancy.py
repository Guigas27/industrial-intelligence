"""Revalidação do vínculo usuário × organização (ADR-002): feita a cada requisição autenticada, no banco."""

from __future__ import annotations

from uuid import UUID

from sqlalchemy import text
from sqlalchemy.orm import Session, sessionmaker

from app.db.session import tenant_session


def get_active_membership(
    user_id: UUID | str, organization_id: UUID | str, *, factory: sessionmaker[Session] | None = None
) -> str | None:
    """Devolve o papel atual do usuário na organização, ou None se não houver vínculo ATIVO.

    Exige também organização ativa e usuário ativo. A política de RLS de ``organization_memberships`` permite
    que o usuário leia os próprios vínculos mesmo sem organização ativa.
    """
    with tenant_session(None, user_id, factory=factory) as session:
        return session.execute(
            text(
                """
                SELECT m.role
                  FROM organization_memberships m
                  JOIN organizations o ON o.id = m.organization_id
                 WHERE m.user_id = :user_id
                   AND m.organization_id = :org_id
                   AND m.status = 'active'
                   AND o.status = 'active'
                """
            ),
            {"user_id": str(user_id), "org_id": str(organization_id)},
        ).scalar_one_or_none()
