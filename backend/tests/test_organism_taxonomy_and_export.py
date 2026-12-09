"""Tests for the organism taxonomy and for the input data export.

Run from the backend directory with dummy configuration, e.g.::

    GOLEM_DATABASE_URL=sqlite+aiosqlite:// GOLEM_SECRET_KEY=x GOLEM_ALGORITHM=HS256 \
    GOLEM_ACCESS_TOKEN_EXPIRE_MINUTES=5 GOLEM_DATA_DIR=/tmp/golem-data \
    GOLEM_DEFAULT_ADMIN_USERNAME=a GOLEM_DEFAULT_ADMIN_PASSWORD=b \
    python -m pytest tests -q
"""
import gzip
import importlib.util
import os
import pathlib
import tempfile
import uuid
import zipfile

import pytest
import sqlalchemy as sa
from alembic.migration import MigrationContext
from alembic.operations import Operations
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.api.v1.routes import organisms as organisms_module
from app.api.v1.schemas.organism import OrganismResponse
from app.config import app_config
from app.db.models.organism import Organism
from app.db.repositories.organism import OrganismRepository
from app.services.auth import get_current_user_optional

MIGRATION = (
    pathlib.Path(__file__).parent.parent
    / "app/db/migrations/versions/3d9a7c51e2b8_add_organism_taxonomy.py"
)


def make_organism(**kwargs) -> Organism:
    defaults = dict(
        name="Arabidopsis thaliana",
        description="ATG, TSS",
        sequences_filename="a.fasta",
        metadata_filename="a.json",
        take_first_transcript_only=True,
        public=True,
    )
    return Organism(**{**defaults, **kwargs})


def test_taxonomy_only_contains_filled_ranks():
    organism = make_organism(
        kingdom="Plantae", phylum=" Streptophyta ", tax_class="", genus=None
    )
    assert organism.taxonomy == {"kingdom": "Plantae", "phylum": "Streptophyta"}


def test_taxonomy_is_empty_by_default():
    assert make_organism().taxonomy == {}


def test_response_schema_exposes_taxonomy_in_camel_case_payload():
    organism = make_organism(kingdom="Plantae", tax_class="Magnoliopsida")
    payload = OrganismResponse.model_validate(organism).model_dump(by_alias=True)
    assert payload["taxonomy"] == {"kingdom": "Plantae", "class": "Magnoliopsida"}
    assert payload["sequencesFilename"] == "a.fasta"


def test_migration_adds_and_removes_the_columns():
    spec = importlib.util.spec_from_file_location("taxonomy_migration", MIGRATION)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    assert migration.down_revision == "106a10ab62af"

    engine = sa.create_engine("sqlite://")
    with engine.begin() as connection:
        connection.execute(
            sa.text("create table organisms (id char(32) primary key, name varchar)")
        )
        connection.execute(sa.text("insert into organisms values ('x', 'Zea mays')"))
        context = MigrationContext.configure(connection)
        with Operations.context(context):
            migration.upgrade()
        columns = {c["name"] for c in sa.inspect(connection).get_columns("organisms")}
        assert set(migration.TAXONOMY_COLUMNS) <= columns
        # existing rows keep working and get empty taxonomy
        row = connection.execute(sa.text("select name, kingdom from organisms")).one()
        assert tuple(row) == ("Zea mays", None)

        with Operations.context(context):
            migration.downgrade()
        columns = {c["name"] for c in sa.inspect(connection).get_columns("organisms")}
        assert not set(migration.TAXONOMY_COLUMNS) & columns


def test_migration_is_the_only_head():
    from alembic.script import ScriptDirectory

    script = ScriptDirectory(str(MIGRATION.parent.parent))
    assert script.get_heads() == ["3d9a7c51e2b8"]


# --------------------------------------------------------------- export route
class FakeRepository:
    def __init__(self, organisms):
        self.organisms = {o.id: o for o in organisms}

    async def get_by_id(self, organism_id):
        return self.organisms.get(organism_id)


def write_gz(path: pathlib.Path, text: str):
    with gzip.open(path, "wt") as f:
        f.write(text)


def make_client(organisms, data_dir):
    # AppConfig is a frozen dataclass: point the route module at a stand-in
    class Config:
        pass

    config = Config()
    config.data_dir = str(data_dir)
    organisms_module.app_config = config

    app = FastAPI()
    app.include_router(organisms_module.organisms_router)
    app.dependency_overrides[OrganismRepository] = lambda: FakeRepository(organisms)
    app.dependency_overrides[get_current_user_optional] = lambda: None
    return TestClient(app)


def test_export_contains_the_right_organism_and_leaves_nothing_behind(tmp_path):
    data = tmp_path / "data"
    data.mkdir()
    one = make_organism(name="One", sequences_filename="one.fasta", metadata_filename="one.json")
    two = make_organism(name="Two", sequences_filename="two.fasta", metadata_filename="two.json")
    write_gz(data / "one.fasta.gz", ">g1\nAAAA\n")
    write_gz(data / "one.json.gz", '{"organism": "one"}')
    write_gz(data / "two.fasta.gz", ">g2\nCCCC\n")
    write_gz(data / "two.json.gz", '{"organism": "two"}')

    client = make_client([one, two], data)
    before = set(pathlib.Path(tempfile.gettempdir()).glob("input_data_*.zip"))
    cwd_before = set(os.listdir("."))

    for organism, fasta, meta in ((one, ">g1", "one"), (two, ">g2", "two")):
        response = client.get(f"/organisms/export/{organism.id}")
        assert response.status_code == 200
        zip_path = tmp_path / f"{organism.name}.zip"
        zip_path.write_bytes(response.content)
        with zipfile.ZipFile(zip_path) as archive:
            names = sorted(archive.namelist())
            assert names == sorted([organism.sequences_filename, organism.metadata_filename])
            assert archive.read(organism.sequences_filename).decode().startswith(fasta)
            assert meta in archive.read(organism.metadata_filename).decode()

    # nothing is left in the working directory or in the temp directory
    assert set(os.listdir(".")) == cwd_before
    assert "input_data.zip" not in os.listdir(".")
    after = set(pathlib.Path(tempfile.gettempdir()).glob("input_data_*.zip"))
    assert after == before


def test_export_of_unknown_organism_is_404(tmp_path):
    client = make_client([], tmp_path)
    assert client.get(f"/organisms/export/{uuid.uuid4()}").status_code == 404


def test_export_of_private_organism_requires_access(tmp_path):
    private = make_organism(public=False)
    client = make_client([private], tmp_path)
    assert client.get(f"/organisms/export/{private.id}").status_code == 404


def test_failed_export_does_not_leave_a_temp_file(tmp_path):
    organism = make_organism()  # its files do not exist
    client = make_client([organism], tmp_path)
    before = set(pathlib.Path(tempfile.gettempdir()).glob("input_data_*.zip"))
    with pytest.raises(FileNotFoundError):
        client.get(f"/organisms/export/{organism.id}")
    assert set(pathlib.Path(tempfile.gettempdir()).glob("input_data_*.zip")) == before
