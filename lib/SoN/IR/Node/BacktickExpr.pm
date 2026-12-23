# ABOUTME: Backtick (shell command) expression node in the Chalk IR.
# ABOUTME: Represents a backtick or qx// expression that captures shell output.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::BacktickExpr :isa(SoN::IR::Value) {
    method operation() { 'BacktickExpr' }
}

SoN::XS::overlay('SoN::IR::Node::BacktickExpr');
