# usage: vfy.pl SONLIB FILE...   SoN::Verify and the clause 3 scan over each probe's wire.
# Prints "V name graph#node rule: detail", "S name graph#node fault", and a summary.
use v5.42.0;
use JSON::PP;
my $lib = shift;
unshift @INC, $lib;
require SoN::Verify;
my ( $wires, $graphs, %viol, %rule, $struct, $assign_nomem, $nowire ) = ( 0, 0 );
$struct = $assign_nomem = $nowire = 0;
for my $f (@ARGV) {
    ( my $name = $f ) =~ s{.*/|\.pl$}{}g;
    my $j = qx($^X -I$lib -MO=-q,SoN,json,not_package=SoN $f 2>/dev/null);
    my $w = eval { decode_json($j) };
    unless ($w) { $nowire++; say "N $name no wire"; next }
    $wires++;
    my $r = SoN::Verify::verify($w);
    $graphs += $r->{graphs};
    for my $v ( $r->{violations}->@* ) {
        $viol{$name}++; $rule{ $v->{rule} }++;
        say "V $name $v->{graph}#$v->{node} $v->{rule}: $v->{detail}";
    }
    my $fault = sub ( $g, $n, $what ) { $struct++; say "S $name $g#$n->{id} $what" };
    say "S $name version $w->{version}" and $struct++ unless ( $w->{version} // 0 ) == 2;
    for my $g ( sort keys $w->{methods}->%* ) {
        my $nodes = $w->{methods}{$g}{nodes} // [];
        my %by = map { $_->{id} => $_ } @$nodes;
        for my $n (@$nodes) {
            my $op = $n->{op} // '';
            my $has = defined $n->{mem_in} && ( !ref $n->{mem_in} || $n->{mem_in}->@* );
            if ( $op =~ /^(?:Return|Unwind|EntryWrite|CellWrite|Delete)$/ && !$has ) { $fault->( $g, $n, "$op with no mem_in" ) }
            if ( $op eq 'Call' && ( $n->{fields}{dispatch_kind} // '' ) ne "builtin" && !$has ) { $fault->( $g, $n, "sub Call with no mem_in" ) }
            $assign_nomem++ if $op eq 'Assign' && !$has;
            next if $op eq "Phi" && $n->{fields}{memory};
            for my $i ( ( $n->{inputs} // [] )->@* ) {
                next unless defined $i && !ref $i;
                my $d = $by{$i} or next;
                my $dop = $d->{op} // '';
                $fault->( $g, $n, "MemStart in a value's inputs" ) if $dop eq 'MemStart';
                $fault->( $g, $n, "memory Phi in a value's inputs" ) if $dop eq 'Phi' && $d->{fields}{memory};
            }
        }
    }
}
say "# wires $wires graphs $graphs; no wire $nowire; probes with a violation ", scalar( keys %viol ), "; structure faults $struct; Assigns with no mem_in $assign_nomem";
say "# $_ $rule{$_}" for sort keys %rule;
