import uuid

from sqlmodel import SQLModel, Field, Relationship

from app.db.models.group import Group, OrganismGroup
from app.db.models.stage_preference import UserStagePreference


class Organism(SQLModel, table=True):
    """An organism on which analysis can be performed."""

    __tablename__ = "organisms"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    name: str
    description: str | None
    sequences_filename: str
    metadata_filename: str
    take_first_transcript_only: bool
    public: bool

    # Taxonomy (all optional) - used to filter organisms in the UI
    kingdom: str | None = Field(default=None)
    phylum: str | None = Field(default=None)
    tax_class: str | None = Field(default=None)
    tax_order: str | None = Field(default=None)
    family: str | None = Field(default=None)
    genus: str | None = Field(default=None)

    groups: list[Group] = Relationship(
        back_populates="organisms",
        link_model=OrganismGroup,
        sa_relationship_kwargs={"lazy": "selectin"},
    )
    stage_preferences: list[UserStagePreference] = Relationship(
        back_populates="organism",
        sa_relationship_kwargs={"lazy": "selectin"},
    )

    @property
    def taxonomy(self) -> dict[str, str]:
        """
        The filled-in taxonomic ranks, e.g. ``{"kingdom": "Plantae"}``.

        Keys are the ranks as the UI knows them (``class`` and ``order``
        are stored in ``tax_class`` / ``tax_order``, which are not keywords).
        """
        ranks = {
            "kingdom": self.kingdom,
            "phylum": self.phylum,
            "class": self.tax_class,
            "order": self.tax_order,
            "family": self.family,
            "genus": self.genus,
        }
        return {
            rank: value.strip() for rank, value in ranks.items() if value and value.strip()
        }

    def __admin_repr__(self, request) -> str:
        """
        Used for displaying the Organism name instead of the UUID in the admin interface.
        """
        if not self.description:
            return self.name

        description = (
            self.description
            if len(self.description) < 10
            else f"{self.description[:10]}..."
        )

        return f"{self.name} ({description})"
