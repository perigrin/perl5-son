# ABOUTME: Deterministic text rendering of SoN IR graphs.
# ABOUTME: Produces one-node-per-line output for testing and debugging.

use v5.42.0;
use feature 'class';
no warnings 'experimental::class';

class SoN::Render::Text 0.01 {

    method render ($graph) {
        my @nodes = $graph->nodes->@*;
        my @lines;

        # Assign display IDs by topological position
        my %display_id;
        my $next = 0;
        for my $node (@nodes) {
            $display_id{$node->id} = $next++;
        }

        for my $node (@nodes) {
            my $did = $display_id{$node->id};
            my $op  = $node->operation;

            # Format inputs as display IDs. An input may be an arrayref of
            # nodes rather than a bare node (e.g. Unwind's exception-args
            # list) -- expand it the same way SoN::IR::Graph::nodes() and
            # the wire serializer already does, rather than assuming
            # every element is blessed.
            my @input_strs = map {
                ref($_) eq 'ARRAY'
                    ? map { '%' . $display_id{$_->id} } $_->@*
                    : '%' . $display_id{$_->id}
            } $node->v1_inputs->@*;

            # Format node-specific attributes. Dispatched by operation name
            # rather than isa() so this renderer works for any node sharing
            # these accessor names, not just the SoN::IR::Node::* subclasses
            # SoN::IR::NodeFactory constructs.
            my @attrs;
            if ($op eq 'Constant') {
                push @attrs, $node->value // 'undef';
            }
            elsif ($op eq 'LexicalAccess') {
                push @attrs, "targ: " . $node->targ;
                push @attrs, "name: '"
                    . ( $node->sigil // '' ) . ( $node->symbol // '' ) . "'";
            }
            elsif ($op eq 'FieldAccess') {
                push @attrs, "index: " . $node->field_index;
                push @attrs, "stash: '" . $node->field_stash . "'";
            }
            elsif ($op eq 'EntryDef') {
                push @attrs, "stash: '" . $node->package . "'";
                push @attrs, "name: '" . $node->symbol . "'";
            }
            elsif ($op eq 'Call') {
                push @attrs, $node->dispatch_kind . ": " . $node->name;
            }
            elsif ($op eq 'Proj') {
                push @attrs, "index: " . $node->index;
            }

            my $detail = '';
            if (@attrs || @input_strs) {
                my @parts;
                push @parts, @attrs;
                push @parts, @input_strs;
                $detail = '(' . CORE::join(', ', @parts) . ')';
            }

            my $stamp_str = '';
            if (defined $node->stamp) {
                $stamp_str = ' [' . $node->stamp->type . ']';
            }

            push @lines, sprintf('%%%d = %s%s%s', $did, $op, $detail, $stamp_str);
        }

        return CORE::join("\n", @lines) . "\n";
    }
}

1;
