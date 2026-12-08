"""Idiolect Core: Model-agnostic phonetic candidate & zero-extra-encoder Acoustic RAG library."""

from .acoustic_rag import AcousticRAG, extract_audio_windows, extract_rag_terms
from .engine import PhoneticEngine
from .lexicon import PersonalPhonemeLexicon
from .phoneme import detect_script_lang, to_phonemes, weighted_phoneme_similarity
from .recommender import MemoryRecommender
from .types import Candidate, CandidateSpan, EngineContext

__all__ = [
    "AcousticRAG",
    "Candidate",
    "CandidateSpan",
    "EngineContext",
    "MemoryRecommender",
    "PersonalPhonemeLexicon",
    "PhoneticEngine",
    "detect_script_lang",
    "extract_audio_windows",
    "extract_rag_terms",
    "to_phonemes",
    "weighted_phoneme_similarity",
]

__version__ = "0.1.0"
