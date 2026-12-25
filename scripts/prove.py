"""Check model-level invariants with Z3. Python 3 + z3-solver, no application access."""
import hashlib
from z3 import And, Bools, If, Implies, Ints, Not, Or, Real, Reals, Solver, sat, unsat

results = []

def check(name, assumptions, goal, witness=False):
    solver = Solver()
    solver.set(timeout=10000)
    solver.add(*assumptions)
    if solver.check() != sat:
        raise RuntimeError(name + " has inconsistent or unknown preconditions")
    solver.add(Not(goal))
    result = solver.check()
    if result != (sat if witness else unsat):
        raise RuntimeError(f"{name}: {result} {solver.reason_unknown()}")
    results.append(("COUNTEREXAMPLE" if witness else "PROVED") + " " + name + "\n")
    print("COUNTEREXAMPLE" if witness else "PROVED", name,
          str(solver.model()).replace("\n", "") if witness else "")

def minimum(x, y):
    return If(x < y, x, y)

def maximum(x, y):
    return If(x > y, x, y)

def clamp(x, lo, hi):
    return minimum(hi, maximum(lo, x))

# Real coordinates. Preconditions describe valid screens after nonfinite fallback.
W, H, left, top, width, height = Reals("W H left top width height")
x, t = clamp(left, 0, W-8), clamp(top, 0, minimum(16, H-16))
w, h = clamp(width, 8, minimum(500, W-x)), clamp(height, 16, minimum(48, H-t))
screen = [W >= 8, H >= 16]
check("geometry.manual", screen, And(x >= 0, t >= 0, t <= 16, w >= 8, h >= 16,
                                     w <= 500, h <= 48, x+w <= W, t+h <= H))
check("geometry.manualAlwaysSpareFile", screen + [W == 1440, H == 900, left == 52, width == 100],
      x+w <= 106, True)
y, primary, visibleTop = Reals("y primary visibleTop")
flip = lambda origin: primary - origin - height
check("geometry.flipTwice", [height > 0], flip(flip(y)) == y)
reserve = H - visibleTop
check("inspection.reservedOnly", screen + [visibleTop >= 0, reserve >= 16, reserve <= 64,
                                          H-t-h >= visibleTop], And(t+h <= reserve, reserve <= H))
native, mask, previous, offset, item, limit = Reals("native mask previous offset item limit")
origin = maximum(native, mask)
edge = maximum(previous, origin + offset)
slot = [previous >= origin, item > 0, edge + item <= limit]
# previous = origin initially. The returned right edge maintains the premise for induction.
check("preview.induction", slot, And(edge >= native, edge >= mask, edge >= previous,
                                     edge + item > previous, edge + item <= limit))
check("preview.nativeGap", slot + [mask <= native, previous <= native + offset], edge == native + offset)
apple, name, nextItem, hasThird = Bools("apple name nextItem hasThird")
slotBeforeFiltering = If(And(apple, name, Or(Not(hasThird), nextItem)),1,-1)
slotAfterFiltering = If(And(apple, name),1,If(And(apple, hasThird, nextItem),2,-1))
check("ax.preserveChildSlots", [], Implies(slotBeforeFiltering >= 0, And(name,slotBeforeFiltering==1)))
check("ax.filterBeforeIndex", [apple, Not(name), hasThird, nextItem], slotAfterFiltering != 2, True)

# Slot routing can be proved for any finite trace by induction on transitions.
old, fresh, callback = Ints("old fresh callback")
valid, armed, sameWindow = Bools("valid armed sameWindow")
commit = And(armed, valid, sameWindow, callback == fresh)
check("shortcut.oldCannotWrite", [old != fresh, callback == old], Not(commit))
cancel, newEvent = Bools("cancel newEvent")
armedAfter = If(Or(cancel, commit), False, armed)
check("shortcut.consumeOnce", [commit], Not(And(armedAfter, newEvent, callback == fresh)))
changed, invalidated = Bools("changed invalidated")
g, changes = Ints("generation changes")
check("overlay.epochInduction", [changes >= 0], Implies(Or(changed, invalidated),
      g + changes + If(Or(changed, invalidated),1,0) > g))
targetA, targetB, currentTarget = Ints("targetA targetB currentTarget")
aba = [targetA != targetB, currentTarget == targetA, callback == old, fresh == old+2]
check("overlay.abaWithGeneration", aba, Not(And(currentTarget == targetA, callback == fresh)))
check("overlay.abaWithoutGeneration", aba, currentTarget != targetA, True)
now, start = Reals("now start")
active, current, paused, granted = Bools("active current paused granted")
inspect = And(current, active, Not(paused), granted, callback == fresh, now < start + 90)
check("inspection.expiry", [now >= start+90], Not(inspect))
check("inspection.replacement", [old != fresh, callback == old], Not(inspect))
check("inspection.cancel", [Or(paused, Not(active), Not(granted))], Not(inspect))
bar, status, matched, sample, fallback = Bools("bar status matched sample fallback")
present = And(bar, status, Or(Not(matched), sample, fallback))
check("visibility.noFullScreenResidue", [Or(Not(bar), Not(status))], Not(present))
check("visibility.noWhitePlaceholder", [matched, Not(sample), Not(fallback)], Not(present))
success, failed = Bools("success failed")
age = Real("age")
keep = And(success, granted, Or(Not(failed), age < 5))
check("sampling.expiryAfterError", [failed, age >= 5], Not(keep))
check("sampling.permissionLoss", [Not(granted)], Not(keep))
check("sampling.unconditionalExpiry", [age == 6, Not(failed), success, granted], Not(keep), True)

# First occurrence invariant. For every fixed key, a further insertion cannot
# change the existing winner. On the first hit it must select the new index.
position, index = Ints("position index")
hit, empty = Bools("hit empty")
winner = If(And(position == -1, hit, Not(empty)),index,position)
check("rules.firstWins", [index >= 0, position >= -1, position < index],
      And(winner >= -1, winner <= index, Implies(position >= 0, winner == position),
          Implies(And(position == -1, hit, Not(empty)),winner == index),
          Implies(And(empty,position == -1), winner == -1)))
lo, hi, v = Reals("lo hi v")
check("preferences.idempotence", [lo <= hi], clamp(clamp(v,lo,hi),lo,hi) == clamp(v,lo,hi))
old0, old1, new0, new1 = Ints("old0 old1 new0 new1")
check("preferences.previousEqualityImpliesUnique", [new0==old0,new1==old1,new0>=0,new1>=0],
      new0 != new1, True)
check("preferences.componentRounding", [], And(clamp(v,0,1)*255 + 0.5 >= 0,clamp(v,0,1)*255 + 0.5 < 256))
check("sampling.linearBlendBound", [v>=0,v<=1], And(v*v*(3-2*v)>=0, v*v*(3-2*v)<=1))

# RGBA arithmetic uses bounded integer dimensions. Equality of input bytes is
# the cache predicate, not a 24-point signature or a probabilistic hash.
cols, rows, otherRows, px, py, channel = Ints("cols rows otherRows px py channel")
size = [cols>=12,cols<=3000,rows>=12,rows<=256]
check("frame.orderedEdgeSamples", [cols >= 12, cols <= 3000, index>=0,index<24],
      Implies(And(index+1<24,cols>=24),((index+1)*(cols-1))/23 > (index*(cols-1))/23))
check("frame.shortEdges", [cols>=12, cols<24, index>=0, index+1<cols],
      And(index*(cols-1)/(cols-1)==index,(index+1)*(cols-1)/(cols-1)==index+1))
check("frame.stride", size + [cols*rows*4 == cols*otherRows*4], rows == otherRows)
address = 4*(py*cols+px)+channel
check("frame.address", size+[px>=0,px<cols,py>=0,py<rows,channel>=0,channel<4],
      And(address >= 0, address < cols*rows*4, address < 2**31))
# Each out-of-bounds neighbour is redirected to a new sentinel at the old
# end of the buffer. Interior pixels must never address that sentinel.
n, extra = Ints("n extra")
cell = py*cols+px
boundary = Or(px==0, px==cols-1, py==0, py==rows-1)
extent = n+extra+If(boundary,1,0)
neighbors = [If(px>0,cell-1,n+extra), If(px+1<cols,cell+1,n+extra),
             If(py>0,cell-cols,n+extra), If(py+1<rows,cell+cols,n+extra)]
check("inpainting.stencil", size+[px>=0,px<cols,py>=0,py<rows,n==cols*rows,extra>=0,extra<n],
      And(*[And(j>=0,j<extent) for j in neighbors]))
a,b,c,d = Reals("a b c d")
check("inpainting.maximumPrinciple", [And(k>=0,k<=255) for k in (a,b,c,d)],
      And((a+b+c+d)/4>=0,(a+b+c+d)/4<=255))
u,v,l,r,t,b,c0,c1,c2,c3 = Reals("u v leftEdge rightEdge topEdge bottomEdge c0 c1 c2 c3")
patch = ((1-u)*l + u*r + (1-v)*t + v*b -
         ((1-u)*(1-v)*c0+u*(1-v)*c1+(1-u)*v*c2+u*v*c3))
for label, side, constraints in [
    ("left",l,[u==0,t==c0,b==c2]), ("right",r,[u==1,t==c1,b==c3]),
    ("top",t,[v==0,l==c0,r==c1]), ("bottom",b,[v==1,l==c2,r==c3])]:
    check("patch."+label,constraints,patch==side)
check("patch.inconsistentCorners", [u==0,v==0,t==20,c0==30], patch==l,True)
# Three distinct names. Each old file is moved before its staged replacement.
# 0 means absent, 1 previous and 2 new. A handled failure runs cleanup.
cut, i = Ints("cut i")
hasOld, = Bools("hasOld")
initial = If(hasOld,1,0)
movedOld, installed = cut >= 2*i+1, cut >= 2*i+2
backup = If(movedOld,initial,0)
onDisk = If(installed,2,If(movedOld,0,initial))
afterRemoval = If(installed,0,onDisk)
afterRecovery = If(backup==1,backup,afterRemoval)
phases = [i>=0,i<3,cut>=0,cut<=6]
check("publish.rollback", phases, afterRecovery==initial)
check("publish.commit", phases+[cut==6], onDisk==2)
# During publication an unlocked reader can see a mixed pair.
zipOnDisk = If(cut>=4,2,If(cut>=3,0,initial))
check("publish.nonAtomicObservation", phases+[hasOld,cut==2,i==0],onDisk==zipOnDisk,True)
check("window.fitsWithMinimum", [W>=760,width>=760], minimum(width,maximum(760,W-32))<=W)
check("window.alwaysFits", [W==700, width==800], minimum(width,maximum(760,W-32))<=W,True)

# For an arbitrary page P assume exactly the selected page is visible.
# Switching hides the old host and creates or shows the requested host.
page, selected, requested = Ints("page selected requested")
wasVisible = page == selected
isVisible = If(requested==selected,wasVisible,If(page==selected,False,Or(page==requested,wasVisible)))
check("navigation.exclusive", [], isVisible==(page==requested))
peek, recording = Bools("peek recording")
check("navigation.cancelOnExit", [requested!=selected],
      Not(Or(And(peek,requested==selected),And(recording,requested==selected))))
# Debounced writes read the model at execution. A flush cancels the delayed
# task, so even a late stale wakeup cannot overwrite the flushed value.
pending, flushed = Ints("pending flushed")
cancelled, = Bools("cancelled")
check("settings.cancelledWrite", [cancelled], If(cancelled,flushed,pending)==flushed)
check("settings.uncancelledStaleCopy", [pending!=flushed,Not(cancelled)],
      If(cancelled,flushed,pending)==flushed,True)

# Current preferences are normalized independently of the retired domain.
currentValue, oldValue, initialValue = Ints("currentValue oldValue initialValue")
hasCurrent, hasLegacy = Bools("hasCurrent hasLegacy")
loaded = If(hasCurrent, currentValue, initialValue)
check("settings.freshStart", [Not(hasCurrent), hasLegacy], loaded == initialValue)
check("settings.legacyFallback", [Not(hasCurrent), hasLegacy, oldValue != initialValue],
      If(hasCurrent, currentValue, If(hasLegacy, oldValue, initialValue)) == initialValue, True)

# A completion consumes its own pending request before allowing the old app to quit.
opening, validApp, finished, alive, beforeDeadline = Bools("opening validApp finished alive beforeDeadline")
consume = And(opening, callback == fresh)
ready = And(validApp, finished, alive, beforeDeadline)
quitOld = And(consume, ready)
check("relaunch.keepOnFailure", [Or(Not(validApp), Not(finished), Not(alive), Not(beforeDeadline))], Not(quitOld))
check("relaunch.ignoreLateResult", [callback == old, old != fresh], Not(quitOld))
check("relaunch.consumeOnce", [consume], Not(And(opening, Not(consume), newEvent, ready)))
check("relaunch.unconditionalQuit", [consume, Not(validApp)], Implies(consume, ready), True)

# Measured manual masks intersect both neighboring controls and the requested box.
appleEnd, nameLeft, nameRight, fileStart = Reals("appleEnd nameLeft nameRight fileStart")
barH, nameTop, nameBottom = Reals("barH nameTop nameBottom")
limitedTop = clamp(top, 0, minimum(16, barH-16))
limitedHeight = clamp(height, 16, minimum(48, barH-limitedTop))
leftEdge = maximum(x, maximum(appleEnd, nameLeft))
rightEdge = minimum(x+w, minimum(fileStart, nameRight))
upper = maximum(limitedTop, nameTop)
lower = minimum(limitedTop+limitedHeight, nameBottom)
measured = screen + [16 <= barH, barH <= 64, barH <= H, nameLeft < nameRight, nameTop < nameBottom,
                     rightEdge-leftEdge >= 8, lower-upper >= 16]
check("manual.measuredNeighbors", measured, And(leftEdge >= appleEnd, rightEdge <= fileStart,
      leftEdge >= nameLeft, rightEdge <= nameRight, leftEdge >= x, rightEdge <= x+w))
check("manual.visibleStrip", screen + [16 <= barH, barH <= 64, barH <= H],
      And(limitedTop >= 0, limitedHeight >= 16, limitedTop+limitedHeight <= barH))
check("manual.measuredVertical", measured, And(upper >= nameTop, lower <= nameBottom,
      upper >= 0, lower <= barH))
check("manual.disjointHidden", screen + [nameRight <= x], rightEdge-leftEdge < 8)

# Single in-flight work with monotonically increasing generations. A wake
# re-enters refresh, which validates the new target independently.
runningGen, olderQueued, latestGen, liveGen = Ints("runningGen olderQueued latestGen liveGen")
queued = If(latestGen != runningGen, latestGen, olderQueued)
wake = queued == liveGen
ordered = [runningGen >= 0, olderQueued == -1, runningGen <= latestGen, latestGen <= liveGen]
check("work.coalescedWake", ordered, wake == And(latestGen > runningGen, latestGen == liveGen))
check("work.supersededWake", [runningGen < olderQueued, olderQueued < latestGen, latestGen <= liveGen],
      wake == (latestGen == liveGen))
check("work.noTimerWait", [runningGen >= 0, runningGen < latestGen, latestGen == liveGen], wake)
check("work.dropWhileBusy", [runningGen >= 0, runningGen < latestGen, latestGen == liveGen],
      Implies(wake, runningGen == liveGen), True)

# Ticket uniqueness is a precondition. A failed read retains good labels only
# for the first two misses. An empty successful read also replaces old labels.
failCount, savedMenu, incomingMenu = Ints("failCount savedMenu incomingMenu")
success, = Bools("success")
menuAfter = If(callback != fresh, savedMenu,
               If(success, incomingMenu, If(failCount >= 2, -1, savedMenu)))
check("preview.retiredTicket", [callback != fresh], menuAfter == savedMenu)
check("preview.successReplaces", [callback == fresh, success], menuAfter == incomingMenu)
check("preview.staleExpiry", [callback == fresh, Not(success), failCount >= 2], menuAfter == -1)
check("preview.geometryOnly", [savedMenu != incomingMenu, callback == fresh, success],
      savedMenu == menuAfter, True)

# A single enumeration supplies the display and the excluded app. Refresh
# invalidates the old pair even when the new list does not include our process.
catalog, requested, displayEpoch, overlayEpoch, ageMs = Ints("catalog requested displayEpoch overlayEpoch ageMs")
hasOverlay, isDisplay = Bools("hasOverlay isDisplay")
validCatalog = And(requested == catalog, hasOverlay, isDisplay, ageMs >= 0, ageMs < 5000)
newOverlay = If(hasOverlay, requested, overlayEpoch)
check("capture.sameEnumeration", [validCatalog, displayEpoch == requested], newOverlay == displayEpoch)
check("capture.noExpiredSource", [Or(ageMs >= 5000, Not(hasOverlay), requested != catalog)], Not(validCatalog))
check("capture.keepOldOverlay", [Not(hasOverlay), overlayEpoch != requested], newOverlay == requested, True)

# Completion observes live policy. An empty alias is a valid mask. -1 denotes a
# rejected delivery in this model, independent of the string supplied at launch.
oldText, liveText, queuedGeneration, liveGeneration = Ints("oldText liveText queuedGeneration liveGeneration")
eligible, sameFront, visibleBar, permitted, awake = Bools("eligible sameFront visibleBar permitted awake")
admitted = And(eligible, sameFront, visibleBar, permitted, awake, queuedGeneration == liveGeneration)
paint = If(admitted, liveText, -1)
check("capture.lateBlank", [admitted, liveText == 0, oldText > 0], paint == 0)
check("capture.rejectRetired", [Or(Not(eligible), Not(awake), Not(permitted), Not(visibleBar),
                                  Not(sameFront), queuedGeneration != liveGeneration)], paint == -1)
check("capture.frozenAlias", [admitted, oldText > 0, liveText == 0], paint == oldText, True)

# Deferred updates store a ticket, never an image. Pending work has a fixed
# deadline and foreground activation consumes it even before that deadline.
redrawAt, nextChange = Ints("redrawAt nextChange")
queuedRedraw, becameActive = Bools("queuedRedraw becameActive")
deferUntil = If(queuedRedraw, redrawAt, nextChange + 150)
check("preview.boundedRedraw", [queuedRedraw, nextChange < redrawAt], deferUntil == redrawAt)
check("preview.foregroundDrain", [becameActive], Not(And(queuedRedraw, Not(becameActive))))

# Pin the names AND expected outcomes. Review intentional changes to this inventory.
inventory = hashlib.sha256("".join(sorted(results)).encode()).hexdigest()
if inventory != "2792ebd2e0ab943f4374b79df050ac857f06c260a4c5362e73fdb6a4f8b471e5":
    raise RuntimeError("Unexpected model inventory: " + inventory)
print("Verified 57 properties and 15 expected counterexamples.")
