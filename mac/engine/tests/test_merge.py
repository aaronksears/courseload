import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import transcribe as t  # noqa: E402


def w(s, e, word):
    return {"start": s, "end": e, "word": word}


def test_words_take_the_overlapping_speaker():
    words = [w(0.0, 0.4, " Hello"), w(0.5, 0.9, " class."), w(5.0, 5.3, " Question?")]
    turns = [(0.0, 2.0, "B"), (4.8, 6.0, "A")]
    out = t.assign_speakers(words, turns)
    assert [x["speaker"] for x in out] == ["B", "B", "A"]


def test_word_between_turns_goes_to_nearest():
    out = t.assign_speakers([w(2.1, 2.3, " um")], [(0.0, 2.0, "A"), (3.0, 4.0, "B")])
    assert out[0]["speaker"] == "A"


def test_no_turns_leaves_speaker_blank():
    assert t.assign_speakers([w(0, 1, " hi")], [])[0]["speaker"] == ""


def test_most_talkative_speaker_becomes_speaker_00():
    words = [w(0, 1, " a"), w(1, 9, " long"), w(9, 10, " b")]
    words[0]["speaker"], words[1]["speaker"], words[2]["speaker"] = "SPEAKER_01", "SPEAKER_01", "SPEAKER_00"
    assert t.rank_speakers(words) == {"SPEAKER_01": "SPEAKER_00", "SPEAKER_00": "SPEAKER_01"}


def test_lines_split_on_speaker_and_pause():
    words = [
        {**w(0.0, 0.5, " Today"), "speaker": "S0"},
        {**w(0.5, 1.0, " mitosis."), "speaker": "S0"},
        {**w(3.0, 3.5, " Next"), "speaker": "S0"},       # pause > 1.5 s
        {**w(3.6, 4.0, " Wait?"), "speaker": "S1"},      # speaker change
    ]
    lines = t.group_lines(words)
    assert [(l["speaker"], l["text"]) for l in lines] == [("S0", "Today mitosis."), ("S0", "Next"), ("S1", "Wait?")]
    assert lines[0]["start"] == 0.0 and lines[0]["end"] == 1.0


def test_long_monologue_breaks_at_sentence_end():
    words = []
    tm = 0.0
    for i in range(80):
        word = " end." if i % 10 == 9 else " word"
        words.append({**w(tm, tm + 0.5, word), "speaker": "S0"})
        tm += 0.5
    lines = t.group_lines(words)
    assert len(lines) > 1
    assert all(l["end"] - l["start"] <= t.LINE_HARD_MAX for l in lines)
    assert all(l["text"].endswith("end.") for l in lines[:-1])


def test_build_lines_end_to_end():
    words = [w(0, 1, " Welcome"), w(1, 2, " back."), w(2.2, 2.6, " Hi!")]
    turns = [(0, 2.1, "x"), (2.1, 3, "y")]
    lines = t.build_lines(words, turns)
    assert [(l["speaker"], l["text"]) for l in lines] == [("SPEAKER_00", "Welcome back."), ("SPEAKER_01", "Hi!")]


def test_missing_token_file_reports_error(tmp_path, capsys):
    code = t.main(["--check", "--hf-token-file", str(tmp_path / "nope")])
    assert code == 1
    assert "ERROR No Hugging Face token" in capsys.readouterr().err
