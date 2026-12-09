import aiofiles, asyncio, uuid

from sqlmodel.ext.asyncio.session import AsyncSession
from starlette_admin import FileField, StringField

from fastapi import Request, UploadFile
from starlette_admin.exceptions import FormValidationError

from app.admin.admin_base import AdminViewBase
from app.config import app_config
from app.db.models.organism import Organism


class OrganismAdminView(AdminViewBase):
    NAME_MIN_LENGTH = 3
    NAME_MAX_LENGTH = 128
    DESCRIPTION_MAX_LENGTH = 1024
    TAXON_MAX_LENGTH = 128
    TAXON_FIELDS = ("kingdom", "phylum", "tax_class", "tax_order", "family", "genus")

    model = Organism
    fields = [
        "name",
        "description",
        StringField("kingdom", help_text="Taxonomy, used to filter organisms (optional)"),
        StringField("phylum"),
        StringField("tax_class", label="Class"),
        StringField("tax_order", label="Order"),
        StringField("family"),
        StringField("genus", help_text="If empty, the first word of the name is used"),
        FileField(
            "sequences_file", label="FASTA File", required=True, accept=".fasta.gz"
        ),
        FileField(
            "metadata_file", label="Metadata File", required=True, accept=".json.gz"
        ),
        FileField(
            "sequences_file_edit", label="Compressed FASTA File", accept=".fasta.gz"
        ),
        FileField(
            "metadata_file_edit", label="Compressed Metadata File", accept=".json.gz"
        ),
        "take_first_transcript_only",
        "public",
        "groups",
    ]
    exclude_fields_from_list = [
        "id",
        "sequences_file",
        "metadata_file",
        "sequences_file_edit",
        "metadata_file_edit",
    ]
    exclude_fields_from_edit = ["id", "sequences_file", "metadata_file"]
    exclude_fields_from_create = ["id", "sequences_file_edit", "metadata_file_edit"]

    async def create(self, request: Request, data: dict) -> Organism:
        session: AsyncSession = request.state.session
        errors: dict[str, str] = {}

        name = data["name"]
        description = data["description"]
        public = data["public"]
        take_first_transcript_only = data["take_first_transcript_only"]
        group_ids = data["groups"]
        sequences_file = data["sequences_file"][0]
        metadata_file = data["metadata_file"][0]

        taxonomy = self._read_taxonomy(data)

        self._validate_name(name, errors)
        self._validate_description(description, errors)
        self._validate_taxonomy(taxonomy, errors)
        self._validate_file(sequences_file, errors, "sequences_file")
        self._validate_file(metadata_file, errors, "metadata_file")

        if errors:
            raise FormValidationError(errors)

        sequence_filename, metadata_filename = await asyncio.gather(
            self._store_file(sequences_file),
            self._store_file(metadata_file),
        )

        groups = await OrganismAdminView._get_groups(session, group_ids)

        organism = Organism(
            name=name,
            description=description,
            public=public,
            take_first_transcript_only=take_first_transcript_only,
            groups=groups,
            sequences_filename=sequence_filename,
            metadata_filename=metadata_filename,
            **taxonomy,
        )

        session.add(organism)
        await session.commit()
        await session.refresh(organism)

        return organism

    async def edit(self, request: Request, pk: uuid.UUID, data: dict) -> Organism:
        session: AsyncSession = request.state.session
        errors: dict[str, str] = {}

        name = data["name"]
        description = data["description"]
        public = data["public"]
        group_ids = data["groups"]
        sequences_file = data["sequences_file_edit"][0]
        metadata_file = data["metadata_file_edit"][0]

        organism = await session.get(Organism, pk)
        taxonomy = self._read_taxonomy(data)

        if name != organism.name:
            self._validate_name(name, errors)

        if description != organism.description:
            self._validate_description(description, errors)

        self._validate_taxonomy(taxonomy, errors)

        if errors:
            raise FormValidationError(errors)

        if sequences_file:
            sequence_filename = await self._store_file(sequences_file)
            organism.sequences_filename = sequence_filename

        if metadata_file:
            metadata_filename = await self._store_file(metadata_file)
            organism.metadata_filename = metadata_filename

        groups = await self._get_groups(session, group_ids)

        organism.name = name
        organism.description = description
        organism.public = public
        organism.groups = groups
        for field, value in taxonomy.items():
            setattr(organism, field, value)

        await session.commit()
        await session.refresh(organism)

        return organism

    @staticmethod
    def _read_taxonomy(data: dict) -> dict[str, str | None]:
        """Taxonomy fields from the form; blank values become ``None``."""
        taxonomy: dict[str, str | None] = {}
        for field in OrganismAdminView.TAXON_FIELDS:
            value = (data.get(field) or "").strip()
            taxonomy[field] = value or None
        return taxonomy

    @staticmethod
    def _validate_taxonomy(taxonomy: dict[str, str | None], errors: dict[str, str]):
        for field, value in taxonomy.items():
            if value is not None and len(value) > OrganismAdminView.TAXON_MAX_LENGTH:
                errors[field] = (
                    f"Must be at most {OrganismAdminView.TAXON_MAX_LENGTH} characters long."
                )

    @staticmethod
    async def _store_file(file: UploadFile) -> str:
        data_dir = app_config.data_dir
        file_path = f"{data_dir}/{file.filename}"
        chunk_size = 1024 * 1024  # 1 MB

        async with aiofiles.open(file_path, "wb") as out_file:
            while content := await file.read(chunk_size):
                await out_file.write(content)

        return file.filename.replace('.gz', '')

    @staticmethod
    def _validate_name(name: str, errors: dict[str, str]):
        min_len, max_len = (
            OrganismAdminView.NAME_MIN_LENGTH,
            OrganismAdminView.NAME_MAX_LENGTH,
        )
        if not (name is not None and min_len <= len(name) <= max_len):
            errors["name"] = (
                f"Organism name must be between {OrganismAdminView.NAME_MIN_LENGTH} and {OrganismAdminView.NAME_MAX_LENGTH} characters long."
            )
            return False

        return True

    @staticmethod
    def _validate_description(description: str, errors: dict[str, str]):
        description = description or ""
        if len(description) > OrganismAdminView.DESCRIPTION_MAX_LENGTH:
            errors["description"] = (
                f"Organism description must at most {OrganismAdminView.DESCRIPTION_MAX_LENGTH} characters long."
            )
            return False

        return True

    @staticmethod
    def _validate_file(file: UploadFile | None, errors: dict[str, str], error_key: str):
        if file is None:
            errors[error_key] = "File is required."
            return False

        return True