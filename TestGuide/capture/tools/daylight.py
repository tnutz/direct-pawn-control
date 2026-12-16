"""Midday (the game's own clock, moved forward to about [time]; setAfterTime takes hours from now) for screenshots. Saves must be blocked."""
import time

import dpctest as T


def noon(hour=12):
    if not T.state().get("save_off"):
        raise T.TestError("saves are not blocked: the clock is left alone")
    h = int(float(T.lua("return sdk.get_managed_singleton('app.TimeManager'):call('get_InGameHour')")))
    if not 9 <= h <= 14:
        T.lua("sdk.get_managed_singleton('app.TimeManager'):call('setAfterTime(System.Int32, System.Int32)', %d, 0) return 1" % ((hour - h) % 24))
        time.sleep(6)
    return T.lua("local t=sdk.get_managed_singleton('app.TimeManager') return t:call('get_InGameDay')..' '..t:call('get_InGameHour')..':'..t:call('get_InGameMinute')")


if __name__ == "__main__":
    T.block_saves()
    print(noon())
