# ABOUTME: Virtual stack state machine for optree translation.
# ABOUTME: Tracks SoN node references to reconstruct data flow from stack operations.

use v5.42.0;
use feature 'class';
use SoN::IR::Stamp;
no warnings 'experimental::class';

class SoN::FromOptree::StackSim 0.01 {
    our $ONE_SIDED;   # see merge
    field @stack;
    field @marks;
    field %scope;
    field $control :param :reader;
    # The current aggregate-memory value (memory-SSA): MemStart at entry, a store
    # node after an element store, a Phi at a merge. An element read takes this as
    # its memory input so pre-store and post-store reads are distinct nodes.
    field $memory :param :reader = undef;
    # The most recent regex match node; $N capture reads resolve to it.
    field $last_match :reader;
    # The match whose captures were merged out of a branch's block under the
    # `#captureN` keys; they stand for it while it is still $last_match.
    field $capture_merge :reader;

    method push_node ($node) {
        push @stack, $node;
    }

    method pop_node () {
        die "Stack underflow" unless @stack;
        return pop @stack;
    }

    # The top-of-stack node without removing it (undef if empty). Lets a handler
    # inspect the operand shape before deciding to consume it.
    method peek_node () {
        return @stack ? $stack[-1] : undef;
    }

    # The node at stack position $i, and its replacement: an operand perl reads
    # by alias is read again once the operands after it have run.
    method node_at ($i) {
        return $stack[$i];
    }

    method replace_at ($i, $node) {
        $stack[$i] = $node;
    }

    method pop_to_mark () {
        die "No mark on mark stack" unless @marks;
        my $mark = pop @marks;
        my @args;
        while (@stack > $mark) {
            unshift @args, pop @stack;
        }
        return \@args;
    }

    method push_mark () {
        push @marks, scalar @stack;
    }

    method has_mark () {
        return scalar @marks;
    }

    # Set the mark positions (stack indices) verbatim, for copying state in snapshot.
    method restore_marks ($positions) {
        @marks = $positions->@*;
    }

    # The stack position of the innermost mark, or 0 when there is none.
    #
    # READ-ONLY, unlike pop_to_mark: a handler that wants the values ABOVE the
    # current mark without claiming the mark itself needs this. Consuming a
    # mark that belongs to an enclosing construct leaves a later handler with
    # none, which surfaces as "No mark on mark stack" -- an internal error
    # rather than an honest GAP.
    method mark_depth () {
        return @marks ? $marks[-1] : 0;
    }

    method stack_depth () {
        return scalar @stack;
    }

    method set_control ($node) {
        $control = $node;
    }

    method set_memory ($node) {
        $memory = $node;
    }

    method set_last_match ($node) {
        $last_match = $node;
    }

    method set_capture_merge ($node) {
        $capture_merge = $node;
    }

    # A BINDING THAT IS ALSO A STORE: a foreach's alias is the element, so a
    # write to it is a store where it stands (FromOptree's foreach walker sets
    # it, local to the body walk). key => code($sim, $new, $old).
    our %ON_DEFINE;

    # Scope: immutable-style variable bindings
    # (how many times a key was defined: a rebind to the node it had is one --
    # FromOptree asks whether a TARGMY op's handler bound its target)
    field %defined;
    method defined_count ($targ) { return $defined{$targ} // 0 }
    # (all keys: whether a storing op's handler bound anything at all)
    method defined_total () { my $n = 0; $n += $_ for values %defined; return $n }

    method define ($targ, $node) {
        $defined{$targ}++;
        my $old = $scope{$targ};
        $scope{$targ} = $node;
        $ON_DEFINE{$targ}->( $self, $node, $old ) if $ON_DEFINE{$targ};
    }

    # (a binding copied, not made: no store)
    method bind ($targ, $node) {
        $scope{$targ} = $node;
    }

    method lookup ($targ) {
        return $scope{$targ};
    }

    method scope_bindings () {
        return {%scope};
    }

    # Create a snapshot for branching. Copies the stack values, mark POSITIONS
    # (verbatim -- push_mark would re-record them at the copy's final depth and
    # collapse them all to the top), scope bindings, and last-match reference.
    method snapshot () {
        my $copy = SoN::FromOptree::StackSim->new(control => $control, memory => $memory);
        $copy->push_node($_) for @stack;
        $copy->restore_marks([@marks]);
        for my $targ (keys %scope) {
            $copy->bind($targ, $scope{$targ});
        }
        $copy->set_last_match($last_match);
        $copy->set_capture_merge($capture_merge);
        return $copy;
    }

    # Merge two states at a convergence point, creating Phi nodes. $owner,
    # when given, is the If/Loop node this Region merges the arms of;
    # set_region wires BOTH the forward pointer (owner.region -> this
    # Region, read by the backend's merge-Phi placement) and the back-
    # pointer (Region.head -> owner, read by the control-chain walk) at
    # produce time, so the loader never has to re-derive them from the
    # control_in chain.
    # Walk a control node back to the Proj its arm hangs off, or undef.
    #
    # The Region input records what ran LAST on an arm (the control-chain
    # link); this recovers what the arm STARTED from (its identity). Doing it
    # once here, at construction, replaces a search in every consumer.
    #
    # Bounded by a seen-set: an arm's control chain is acyclic, but a loop
    # back-edge elsewhere in the graph must not turn a shape this cannot
    # classify into a hang -- the failure mode that made an earlier
    # producer-side descent recurse forever on `perl -MO=SoN -e 'sub foo {42}'`.
    #
    # Exposed as SoN::FromOptree::StackSim::arm_proj so FromOptree's
    # single-exit merge can use the SAME walk rather than keeping its own copy.
    # It had one inline (a hand-written "while not Proj, follow control_in"),
    # which is the fourth place this search had been written.
    sub arm_proj ($node) { return _arm_proj($node) }

    sub _arm_proj ($node) {
        my %seen;
        while (defined $node && ref $node) {
            my $id = eval { $node->id };
            last if defined $id && $seen{$id}++;
            my $op = $node->can('operation') ? $node->operation : '';
            return $node if $op eq 'Proj';

            # A NESTED MERGE. Do NOT descend into its arms -- those belong to
            # the inner branch and picking one would attribute this slot to the
            # wrong side. But the merge itself sits on exactly one arm of the
            # OUTER branch, and that arm is recoverable: Region.head is the
            # inner If, whose control_in is the outer Proj. Step THROUGH the
            # merge to its head rather than stopping.
            #
            # Stopping here was correct for a flat branch and wrong for a nested
            # one: the outer Phi's arm IS the inner Region, so the walk returned
            # undef and merge()'s all-or-nothing guard dropped predecessors for
            # the outer merge entirely. The backend then fell back to the Region
            # search, which paired the arms backwards and emitted a phi naming a
            # value defined in the merge block as arriving from the else block --
            # rejected by lli as "Instruction does not dominate all uses!".
            if ($op eq 'Region') {
                my $head = $node->can('head') ? $node->head : undef;
                # A ONE-INPUT REGION HAS NO BRANCH TO STEP OVER. A string
                # eval closes its trap with one (Region over its Coerce), and
                # stopping there left an arm holding `eval $c` with no
                # identity -- "a join Phi with 2 inputs and 0 predecessors".
                if (!defined $head && $node->can('inputs')
                    && $node->v1_inputs->@* == 1) {
                    $node = $node->v1_inputs->[0];
                    next;
                }
                last unless defined $head && ref $head;
                $node = $head->can('control_in') ? $head->control_in : undef;
                next;
            }

            $node = $node->can('control_in') ? $node->control_in : undef;
        }
        return undef;
    }

    # The arm Proj of $owner itself. An arm can hold a NESTED If with no
    # Region -- its other arm left by `return` or `last` -- and the first
    # Proj up the chain is then the inner If's: `if (C) { return if D; pop
    # @o }` paired the outer join's Phi with the inner arm, and the copy
    # into it was emitted before the pop it reads. Step up through such an
    # If to the one being merged; with no owner, or none reached, the
    # nearest Proj as before.
    sub _owner_arm_proj ($node, $owner) {
        my $proj = _arm_proj($node);
        return $proj unless defined $owner && defined $proj;
        my ($p, %seen) = ($proj);
        while (defined $p && !$seen{ $p->id }++) {
            my $if = $p->v1_inputs->[0];
            return $p if !defined $if || $if == $owner;
            $p = $if->can('control_in') ? _arm_proj($if->control_in) : undef;
        }
        return $proj;
    }

    # A MERGE YIELDS THE JOIN OF ITS ARMS, when both arms say something. A
    # merge Phi built here was left Unknown until B::SoN's post-pass, but a
    # loop that carries it reads it DURING the walk: _patch_loop_phi refuses an
    # unstamped back-edge. Measured on perl's comp/require.t, where `$i++`
    # (an Increment, stamped Scalar) under `print "not " unless ...` merged to
    #
    #     Phi/Unknown(Increment/Scalar, Increment/Scalar)
    #
    # and the loop refused. An Unknown arm leaves the Phi Unknown -- that
    # poisoning is honest and the loop handler's own rule. The `next if` path
    # in _walk_loop_body already stamped its merges this way; this is the same
    # rule at the one place every merge Phi is built.
    sub _joined_stamp ($x, $y) {
        # TWO ARRAYS MERGE TO AN ARRAY, two hashes to a hash, though a pad
        # array bound by push carries no stamp: joined as a List, the
        # renderer declared the merge a scalar (`02` for `aabbab`).
        # THROUGH AN UNSTAMPED MERGE TOO: a loop's Phi of `@body`, or a
        # ternary over one, carries the pad array it started from, and
        # `@body = $s->@* if defined $s` in a loop merged to `$phi71` --
        # the array's last element (chalk's Perl::Actions::MethodDefinition).
        my %seen;
        my $walk = sub ($n) {
            return '' if !defined $n || $seen{ builtin::refaddr($n) }++;
            return $n->sigil if $n->isa('SoN::IR::Node::LexicalAccess')
                && ($n->sigil // '') =~ /\A[\@%]\z/;
            my $t = $n->can('stamp') && $n->stamp ? $n->stamp->type : '';
            return $t eq 'Array' ? '@' : $t eq 'Hash' ? '%' : ''
                if $t ne '' && $t ne 'Unknown';
            my @in = $n->isa('SoN::IR::Node::Phi') ? ($n->v1_inputs // [])->@*
                   : $n->isa('SoN::IR::Node::TernaryExpr') ? (($n->v1_inputs // [])->@*)[1, 2]
                   : ();
            for my $i (@in) {
                my $s = __SUB__->($i);
                return $s if $s;
            }
            return '';
        };
        my $agg = sub ($n) { %seen = (); $walk->($n) };
        my $ax = $agg->($x);
        return (stamp => SoN::IR::Stamp->new(type => $ax eq '@' ? 'Array' : 'Hash'))
            if $ax && $ax eq $agg->($y);
        return () unless $x->can('stamp') && $y->can('stamp');
        my ($sx, $sy) = ($x->stamp, $y->stamp);
        return () unless defined $sx && defined $sy
            && $sx->type ne 'Unknown' && $sy->type ne 'Unknown';
        return (stamp => SoN::IR::Stamp::join($sx, $sy));
    }

    sub _r ($n) { blessed($n) && $n->can('resolved') ? $n->resolved : $n }

    method merge ($other, $factory, $owner = undef) {
        # The Region input stays the arm's LAST control node -- it is the
        # control-chain link, and substituting the Proj here severs the effects
        # behind it (measured: dropped a Print, broke
        # t/from-optree-bare-block.t).
        my $region = $factory->make_cfg('Region',
            inputs => [$control, $other->control]);
        $owner->set_region($region) if defined $owner;

        # Arm IDENTITY, recorded separately so the consumer does not have to
        # search for it. Supplied only when BOTH arms resolve to a Proj: a
        # partial list would be worse than none, since the consumer pairs by
        # position and a missing entry would silently mis-pair.
        my $mine_proj   = _owner_arm_proj($control, $owner);
        my $theirs_proj = _owner_arm_proj($other->control, $owner);
        my @preds = (defined $mine_proj && defined $theirs_proj)
            ? ($mine_proj, $theirs_proj)
            : ();

        # Create Phi nodes for scope variables that differ, in a fixed order:
        # hash order made the node ids, and so the IR, differ between runs.
        # (a forwarded loop Phi is the node it stands for: _r)
        my $other_scope = $other->scope_bindings;
        # A SLOT ONE ARM BOUND AND THE OTHER DID NOT: a `my` declared under a
        # modifier (`my @e = (7, 8) if $c`) is in scope after the join, and
        # where its arm was skipped it holds what its pad holds. Kept as the
        # one arm's value it was the list on both paths; dropped, the store
        # was lost (sixth final audit, U3). $ONE_SIDED (set by the walk) says
        # that value, or undef where the slot is no such `my`.
        if ($ONE_SIDED) {
            for my $targ (sort keys %scope) {
                next if exists $other_scope->{$targ};
                $other_scope->{$targ} = $ONE_SIDED->($factory, $targ, $scope{$targ}) // next;
            }
            for my $targ (sort keys %$other_scope) {
                next if exists $scope{$targ};
                $scope{$targ} = $ONE_SIDED->($factory, $targ, $other_scope->{$targ}) // next;
            }
        }
        for my $targ (sort keys %scope) {
            if (exists $other_scope->{$targ}
                && _r($scope{$targ}) != _r($other_scope->{$targ})) {
                my $phi = $factory->make('Phi',
                    inputs => [$scope{$targ}, $other_scope->{$targ}],
                    region => $region,
                    (@preds ? (predecessors => [@preds]) : ()),
                    _joined_stamp($scope{$targ}, $other_scope->{$targ}),
                );
                $scope{$targ} = $phi;
            }
        }

        # Merge stack: create Phi for differing stack positions
        # (for expressions on the stack at branch point)
        if (@stack && $other->stack_depth) {
            my $other_top = $other->pop_node;
            my $my_top = pop @stack;
            if (_r($my_top) != _r($other_top)) {
                my $phi = $factory->make('Phi',
                    inputs => [$my_top, $other_top],
                    region => $region,
                    (@preds ? (predecessors => [@preds]) : ()),
                );
                push @stack, $phi;
            } else {
                push @stack, $my_top;
            }
        }

        # Merge memory (memory-SSA): if the two arms' memory differs (a store
        # happened in one arm), create a memory Phi over the region, mirroring the
        # scope-var merge. Straight-line code never reaches here. NOTE (phase 2a):
        # the producer builds the memory Phi, but its BACKEND lowering is phase
        # 2b -- a branch-with-store read that reaches a memory Phi is an honest
        # backend GAP until then, never a miscompile.
        my $other_memory = $other->memory;
        if (defined $memory && defined $other_memory && _r($memory) != _r($other_memory)) {
            $memory = $factory->make('Phi',
                inputs => [$memory, $other_memory],
                region => $region,
                (@preds ? (predecessors => [@preds]) : ()),
                memory => 1,
            );
        }

        $control = $region;
        return $region;
    }
}

SoN::XS::overlay('SoN::FromOptree::StackSim');

1;
