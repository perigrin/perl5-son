# ABOUTME: The element scalars of an array, taken where it stands: the list a map or grep walks.
# ABOUTME: Its elements are the array's own scalars (aliases), not copies of their values.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# `map { $_->$m() } @$r`: perl pushes @$r's element scalars before the block
# runs, and walks them -- a shift in the block leaves the list whole, a store
# into an element is seen through the alias. An AliasList of the array, made
# before the loop, is that list; the loop counts it and reads its elements
# (by memory: a store through a cell is seen). Input: the array read.
# Design: docs/memory/a-map-over-an-array-walks-its-scalars-as-pushed.md.
class SoN::IR::Node::AliasList :isa(SoN::IR::Value) {
    method operation() { 'AliasList' }
}
