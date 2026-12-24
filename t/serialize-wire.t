# ABOUTME: Tests for SoN::Serialize::Sereal — serializes SoN::IR::Graph to the wire.
# ABOUTME: Verifies structure, field extraction, and determinism of to_sereal.

use v5.42.0;
use Test2::V0;

use SoN::IR::NodeFactory;
use SoN::IR::Graph;
use SoN::IR::Stamp;
use Sereal::Decoder ();
use SoN::Serialize::Sereal qw(to_sereal);

# from_json/_deserialize_graph were deleted from SoN::Serialize::Sereal, and this
# repo now carries NO loader at all: it is the producer side, and loading is
# chalk's contract, covered there (e.g. t/bootstrap/ir-node-unify-roundtrip.t
# for the loop-Phi defer-patch this file used to test here). The round-trip
# subtests that only exercised a deserializer's own defer-patch/reconstruction
# behavior were removed rather than retargeted -- they were never asserting a
# still-live producer-side contract.

# ---- helpers ----

sub make_simple_graph () {
    my $factory = SoN::IR::NodeFactory->new();
    my $start   = $factory->make_cfg('Start');
    my $const   = $factory->make('Constant', value => '42', const_type => 'integer');
    my $ret     = $factory->make_cfg('Return', inputs => [$start, $const]);
    return SoN::IR::Graph->new(start => $start, returns => [$ret]);
}

# ====================================================
# 1. Basic serialization: structure of the output
# ====================================================

subtest 'to_sereal produces expected top-level structure' => sub {
    my $graph = make_simple_graph();
    my $json  = to_sereal({ 'Foo::bar' => $graph });

    my $data = Sereal::Decoder->new->decode($json);
    is($data->{version}, 2, 'version field is 2');
    is([ keys $data->{methods}->%* ], ['Foo::bar'], 'method name in output');
    is([ sort keys $data->{methods}{'Foo::bar'}->%* ], [qw(nodes returns start)], 'the keys of a method');
};

subtest 'to_sereal emits correct node ops' => sub {
    my $graph = make_simple_graph();
    my $json  = to_sereal({ 'test::fn' => $graph });

    is([ sort map { $_->{op} } Sereal::Decoder->new->decode($json)->{methods}{'test::fn'}{nodes}->@* ],
        [qw(Constant Return Start)], 'each op present');
};

subtest 'to_sereal emits Constant fields' => sub {
    my $graph = make_simple_graph();
    my $json  = to_sereal({ 'test::fn' => $graph });

    my $data  = Sereal::Decoder->new->decode($json);
    my $nodes = $data->{methods}{'test::fn'}{nodes};
    my ($const_node) = grep { $_->{op} eq 'Constant' } $nodes->@*;

    ok(defined $const_node, 'found Constant node');
    is($const_node->{fields}{const_type}, 'integer', 'const_type field present');
    is($const_node->{fields}{value},      '42',      'value field present');
};

subtest 'start and returns use positional IDs' => sub {
    my $graph = make_simple_graph();

    my $json   = to_sereal({ 'test::fn' => $graph });
    my $data   = Sereal::Decoder->new->decode($json);
    my $method = $data->{methods}{'test::fn'};

    my $start_id   = $method->{start};
    my $return_ids = $method->{returns};

    ok(defined $start_id,    'start field defined');
    ok(ref $return_ids eq 'ARRAY', 'returns is array');
    ok(scalar $return_ids->@* > 0, 'returns is non-empty');

    # The start node must have op=Start
    my $start_node = $method->{nodes}[$start_id];
    is($start_node->{op}, 'Start', 'start ID points to Start node');

    # Each return ID must have op=Return or op=Unwind
    for my $rid ($return_ids->@*) {
        my $rnode = $method->{nodes}[$rid];
        ok($rnode->{op} eq 'Return' || $rnode->{op} eq 'Unwind',
            "return ID $rid points to Return/Unwind node");
    }
};

# ====================================================
# 2. Determinism
# ====================================================

subtest 'serialize same graph twice produces identical output' => sub {
    my $graph  = make_simple_graph();
    my $json1  = to_sereal({ 'det::fn' => $graph });
    my $json2  = to_sereal({ 'det::fn' => $graph });
    is($json1, $json2, 'output is byte-identical across two calls');
};

# ====================================================
# 3. Multiple methods
# ====================================================

subtest 'multiple named methods serialize under distinct keys' => sub {
    my $factory = SoN::IR::NodeFactory->new();

    my $start1 = $factory->make_cfg('Start');
    my $c1     = $factory->make('Constant', value => '10', const_type => 'integer');
    my $ret1   = $factory->make_cfg('Return', inputs => [$start1, $c1]);
    my $g1     = SoN::IR::Graph->new(start => $start1, returns => [$ret1]);

    my $start2 = $factory->make_cfg('Start');
    my $c2     = $factory->make('Constant', value => 'hi', const_type => 'string');
    my $ret2   = $factory->make_cfg('Return', inputs => [$start2, $c2]);
    my $g2     = SoN::IR::Graph->new(start => $start2, returns => [$ret2]);

    my $json = to_sereal({ 'Alpha::one' => $g1, 'Beta::two' => $g2 });

    my $data = Sereal::Decoder->new->decode($json);
    ok(exists $data->{methods}{'Alpha::one'}, 'Alpha::one present');
    ok(exists $data->{methods}{'Beta::two'},  'Beta::two present');

    my ($c1_node) = grep { $_->{op} eq 'Constant' }
        $data->{methods}{'Alpha::one'}{nodes}->@*;
    my ($c2_node) = grep { $_->{op} eq 'Constant' }
        $data->{methods}{'Beta::two'}{nodes}->@*;

    is($c1_node->{fields}{value}, '10', 'Alpha::one constant value serialized');
    is($c2_node->{fields}{value}, 'hi', 'Beta::two constant value serialized');
};

# ====================================================
# 4. Unwind's arrayref input (exception args)
# ====================================================

# An Unwind's inputs[0] is the exception-args ARRAYREF, not a bare node (see
# SoN::IR::Node::Unwind's ABOUTME). The topo-order DFS must still treat the
# arrayref's elements as producer edges -- otherwise a Constant referenced
# only through that arrayref can be emitted AFTER the Unwind that points to
# it, a forward reference the Chalk-side loader rejects outright.
subtest 'Unwind exception-args node is topo-ordered before the Unwind' => sub {
    my $factory = SoN::IR::NodeFactory->new();

    my $start = $factory->make_cfg('Start');
    my $msg   = $factory->make('Constant', value => 'boom', const_type => 'string');
    my $unwind = $factory->make_cfg('Unwind', inputs => [[$msg]]);
    $unwind->set_control_in($start);

    my $graph = SoN::IR::Graph->new(start => $start, returns => [$unwind]);
    my $json  = to_sereal({ 'Gamma::three' => $graph });

    my $data   = Sereal::Decoder->new->decode($json);
    my $method = $data->{methods}{'Gamma::three'};

    my ($unwind_id) = grep { $method->{nodes}[$_]{op} eq 'Unwind' }
        0 .. $#{ $method->{nodes} };
    my ($msg_id) = grep { $method->{nodes}[$_]{op} eq 'Constant' }
        0 .. $#{ $method->{nodes} };

    ok(defined $unwind_id, 'Unwind node present');
    ok(defined $msg_id,    'exception-arg Constant node present');
    ok($msg_id < $unwind_id,
        "args Constant (index $msg_id) precedes Unwind (index $unwind_id)");

    is($method->{nodes}[$unwind_id]{inputs}, [$msg_id],
        "Unwind's inputs[0] is the resolved index of the args Constant");
};

done_testing;
