class_name Layers
## Physics collision layers. Names match Project Settings > Layer Names > 3D Physics.

const SKATER_WALLS := 1 << 0  ## Tall invisible walls that keep skaters on the rink.
const PUCK_BANKS := 1 << 1    ## Low snowbanks. A lifted puck clears them and is lost in the snow.
const GOALS := 1 << 2
const SKATERS := 1 << 3
const PUCK := 1 << 4
