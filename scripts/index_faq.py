"""Load the FAQ and policy documents into Azure AI Search, one chunk per "## " section.

Each chunk is stored with its text and an embedding (a list of 1,536 numbers describing its meaning),
so the app can find relevant passages by keywords and by meaning ("hybrid search").

Run from the repo root after `az login`:
    export SEARCH_ENDPOINT=$(terraform -chdir=infra output -raw search_endpoint)
    export OPENAI_ENDPOINT=$(terraform -chdir=infra output -raw openai_endpoint)
    python scripts/index_faq.py            # create or update the index and upload
    python scripts/index_faq.py --dry-run  # just show the chunks
"""

import argparse
import os
import re
import sys
from pathlib import Path

INDEX = os.environ.get("SEARCH_INDEX", "faq")
EMBED_DEPLOYMENT = os.environ.get("OPENAI_EMBED_DEPLOYMENT", "embed")
DIMENSIONS = 1536  # text-embedding-3-small


def chunks(folder: Path):
    for path in sorted(folder.glob("*.md")):
        text = path.read_text(encoding="utf-8")
        doc_title = (re.search(r"^# (.+)$", text, re.M) or [None, path.stem])[1].strip()
        for i, section in enumerate(re.split(r"^## ", text, flags=re.M)[1:], start=1):
            heading, _, body = section.partition("\n")
            yield {
                "id": f"{path.stem}-{i}",
                "source": path.name,
                "title": f"{doc_title}: {heading.strip()}",
                "content": body.strip(),
            }


def create_index(index_client):
    from azure.search.documents.indexes.models import (
        HnswAlgorithmConfiguration,
        SearchableField,
        SearchField,
        SearchFieldDataType,
        SearchIndex,
        SimpleField,
        VectorSearch,
        VectorSearchProfile,
    )

    fields = [
        SimpleField(name="id", type=SearchFieldDataType.String, key=True),
        SimpleField(name="source", type=SearchFieldDataType.String, filterable=True),
        SearchableField(name="title", type=SearchFieldDataType.String),
        SearchableField(name="content", type=SearchFieldDataType.String, analyzer_name="en.microsoft"),
        SearchField(
            name="content_vector",
            type=SearchFieldDataType.Collection(SearchFieldDataType.Single),
            searchable=True,
            vector_search_dimensions=DIMENSIONS,
            vector_search_profile_name="default",
        ),
    ]
    vector_search = VectorSearch(
        algorithms=[HnswAlgorithmConfiguration(name="hnsw")],
        profiles=[VectorSearchProfile(name="default", algorithm_configuration_name="hnsw")],
    )
    index_client.create_or_update_index(SearchIndex(name=INDEX, fields=fields, vector_search=vector_search))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--folder", default="faq")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    docs = list(chunks(Path(args.folder)))
    if args.dry_run:
        for d in docs:
            print(f"{d['id']:<28} {d['title']}")
        print(f"{len(docs)} chunks")
        return

    from azure.identity import AzureCliCredential, get_bearer_token_provider
    from azure.search.documents import SearchClient
    from azure.search.documents.indexes import SearchIndexClient
    from openai import AzureOpenAI

    for name in ("SEARCH_ENDPOINT", "OPENAI_ENDPOINT"):
        if not os.environ.get(name):
            sys.exit(f"Set {name} first (see the top of this file)")

    credential = AzureCliCredential()  # your own `az login`, no keys
    openai = AzureOpenAI(
        azure_endpoint=os.environ["OPENAI_ENDPOINT"],
        azure_ad_token_provider=get_bearer_token_provider(credential, "https://cognitiveservices.azure.com/.default"),
        api_version="2025-04-01-preview",
    )
    vectors = openai.embeddings.create(model=EMBED_DEPLOYMENT, input=[f"{d['title']}\n{d['content']}" for d in docs])
    for doc, item in zip(docs, vectors.data, strict=True):
        doc["content_vector"] = item.embedding

    create_index(SearchIndexClient(os.environ["SEARCH_ENDPOINT"], credential))
    results = SearchClient(os.environ["SEARCH_ENDPOINT"], INDEX, credential).merge_or_upload_documents(docs)
    print(f"Uploaded {sum(r.succeeded for r in results)} of {len(docs)} chunks to index '{INDEX}'")


if __name__ == "__main__":
    main()
