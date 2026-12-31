# ABOUTME: Anonymous subroutine (closure) node in the Chalk IR.
# ABOUTME: Holds a nested SoN::IR::Graph for the sub body.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# The `methods` key holding this sub's body. The body is its OWN graph
# beside the others, not nested here -- see FromOptree's %ANON_BODIES for
# why (a nested graph has no serializer arm on either side of the wire and
# would be silently dropped).
#
# For a NON-CAPTURING anon sub the name IS the identity: the site is what
# perl itself shares CVs by, across loop iterations and call frames alike.
#
# A CAPTURING ONE IS THE NAME PLUS ITS CELLS, and the cells are the INPUTS.
# That split is the whole closure representation: the name addresses one
# shared body, the inputs are the per-closure environment. `captures` names
# the variables positionally so a consumer can match input N to the body's
# CellParam(index=N) -- the body is a separate graph, so the correspondence
# has to be on the wire rather than implied by a shared pad.
# field $name
# field $graph
# field $captures
# field $anon_id

class SoN::IR::Node::AnonSub :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::AnonSub');
