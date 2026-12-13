"""Stream now, copy meanwhile: a copy from another PC keeps to a speed limit the app can change
while it runs (lancopy.Limit reads it from a file once a second)."""
from cornerplay import lancopy


class Clock:
    def __init__(self):
        self.t = 100.0
        self.slept = 0.0

    def now(self):
        return self.t

    def wait(self, s):
        self.slept += s
        self.t += s


def _copy(limit, clock, mb):
    for _ in range(mb):
        limit.sleep(1_000_000, clock=clock.now, wait=clock.wait)


def test_no_file_means_no_limit(tmp_path):
    clock = Clock()
    _copy(lancopy.Limit(str(tmp_path / "missing")), clock, 50)
    assert clock.slept == 0
    _copy(lancopy.Limit(""), clock, 50)
    assert clock.slept == 0


def test_keeps_to_the_limit_and_follows_changes(tmp_path):
    f = tmp_path / "limit"
    f.write_text("10")
    clock, limit = Clock(), lancopy.Limit(str(f))
    _copy(limit, clock, 50)
    assert 4.5 <= clock.slept <= 5.1  # 50 MB at 10 MB/s
    f.write_text("")                  # the stream ended
    clock.t += 1
    before = clock.slept
    _copy(limit, clock, 50)
    assert clock.slept == before


def test_junk_in_the_file_is_no_limit(tmp_path):
    f = tmp_path / "limit"
    f.write_text("fast please")
    clock = Clock()
    _copy(lancopy.Limit(str(f)), clock, 20)
    assert clock.slept == 0
