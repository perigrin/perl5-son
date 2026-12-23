# ABOUTME: Whether an alias may be carried as a value, decided over the whole wire: what each
# ABOUTME: node and each sub (through its calls) may store. The proof SoN::Promote promotes by.
package SoN::AliasProof;
use v5.42.0;
use B::SoN::EffectTable ();

# THE PASS'S PROOF. The promotion pass (SoN::Promote) rewrites a place into a
# value where this says the alias is private. The verifier's V14 does NOT ask
# it again (audit 4, X5: asking the same predicate, it passed the 16 wrong
# answers this made); it checks by SoN::PromotedPrivate, a rule of its own,
# which the pass asks too. The proof is over the wire alone -- every graph
# of the program is there -- and never over how a store is spelled in the
# optree (audit 3, risk 1: `tr` where `=` was listed). A store is what the wire says writes memory: a node
# with `mem_out`, by its targets; a sub call, by what its subs store, closed
# over the wire; a call of no sub the wire holds, everything.
#
# A SOURCE is the storage an access names:
#   '$P::x'           a package scalar
#   'my:G:$x'         a `my` scalar in memory, of graph G (only G names it)
#   'cell:G:N'        a captured variable's cell (any call may store it)
#   'F:$x'            a class field
#   'agg:@P::a' 'agg:@G:a'   an aggregate, package or `my`
#   'elem:<agg>'      an element of it (any element: keys are not compared)
#   'R:scalar' 'R:array' 'R:hash'   one reached through a reference
#   'P'               an element of this sub's own @_ (an alias of the caller's)
# An EFFECT is a source a store may write, or 'any'.

sub new ( $class, $wire ) {
    my $m = $wire->{methods} // {};
    my %g = map { ( $_ => $m->{$_} ) } keys $m->%*;
    # (the BEGIN and END blocks call subs too)
    my $i = 0;
    $g{ 'phase#' . $i++ } = $_ for ( $wire->{phase_blocks} // [] )->@*;
    my $s = bless { wire => $wire, g => \%g, by => {}, cons => {} }, $class;
    for my $name ( keys %g ) {
        my %by = map { ( $_->{id} => $_ ) } ( $g{$name}{nodes} // [] )->@*;
        $s->{by}{$name} = \%by;
        my %cons;
        for my $n ( values %by ) {
            push $cons{$_}->@*, $n for grep { defined && !ref } ( $n->{inputs} // [] )->@*;
        }
        $s->{cons}{$name} = \%cons;
    }
    return $s;
}

sub graphs ($s)            { return sort keys $s->{g}->%* }
sub node ( $s, $g, $id )   { return defined $id && !ref $id ? $s->{by}{$g}{$id} : undef }
sub nodes ( $s, $g )       { return ( $s->{sorted}{$g} //= [ sort { $a->{id} <=> $b->{id} } values $s->{by}{$g}->%* ] )->@* }
sub consumers ( $s, $g, $n ) { return ( $s->{cons}{$g}{ $n->{id} } // [] )->@* }
sub _f ($n)                { return $n->{fields} // {} }
sub is_sub_call ($n)       { return $n->{op} eq 'Call' && ( _f($n)->{dispatch_kind} // '' ) ne 'builtin' }

# src($g, $n) -> the source an access node names (see above), or undef for a value.
sub src ( $s, $g, $n ) {
    return undef unless $n;
    my ( $op, $f ) = ( $n->{op}, _f($n) );
    my $sig = $f->{sigil} // '';
    if ( $op eq 'EntryDef' ) {
        my $name = ( $f->{package} // 'main' ) . "::$f->{symbol}";
        return $sig eq '$' ? '$' . $name : "agg:$sig$name";
    }
    if ( $op eq 'LexicalAccess' ) {
        return $sig eq q{$} ? "my|$g|\$$f->{symbol}" : "agg:$sig|$g|$f->{symbol}"
            unless $f->{shared};
        return $sig eq '$' ? "my:\$$f->{symbol}" : "agg:$sig$f->{symbol}";
    }
    return "agg:$f->{sigil}|$g|$f->{symbol}" if $op =~ /\A(?:ArrayLiteral|HashLiteral)\z/ && defined $f->{symbol} && $f->{symbol} !~ /::/;
    # (a package aggregate's literal names it `@main::a`, its sigil in it)
    return 'agg:' . ( $f->{symbol} =~ /\A[\@%]/ ? $f->{symbol} : "$f->{sigil}$f->{symbol}" ) if $op =~ /\A(?:ArrayLiteral|HashLiteral)\z/ && defined $f->{symbol};
    return 'cell:' . $g . ':' . ( $n->{inputs}[0] // '' ) if $op eq 'CellRead';
    return 'F:' . $sig . ( $f->{name} // $f->{symbol} // '' ) if $op eq 'FieldAccess';
    return 'P' if $op eq 'ArgsSource';
    if ( $op eq 'Subscript' ) {
        my $c = $s->node( $g, $n->{inputs}[0] );
        return 'P' if $c && $c->{op} eq 'ArgsSource';
        my $cs = $s->_container( $g, $c, $f->{kind} // 'array' );
        return $cs if $cs =~ /\AR:/;
        # (an element at a constant index names it: `$a[1] = 9` is not `$a[0]`.
        # An array's index is a number that wraps: named only as a
        # non-negative integer literal -- `$a[-2]`, `$a[0.5]`, `$a["0"]` and
        # `$a[!1]` may be `$a[0]` (fifth final audit, Q10). A hash's key only
        # as a string.)
        my $ix  = $s->node( $g, $n->{inputs}[1] );
        my $ixf = $ix && $ix->{op} eq 'Constant' ? _f($ix) : {};
        my $known = ( $f->{kind} // 'array' ) eq 'hash'
            ? ( $ixf->{const_type} // '' ) eq 'string' && defined $ixf->{value}
            : ( $ixf->{const_type} // '' ) eq 'integer' && ( $ixf->{value} // '' ) =~ /\A(?:0|[1-9][0-9]*)\z/;
        return $known ? "elem:$cs#$ixf->{value}" : "elem:$cs";
    }
    if ( $op eq 'PostfixDeref' ) {
        my $r = $s->node( $g, $n->{inputs}[0] );
        return $s->src( $g, $s->node( $g, $r->{inputs}[0] ) ) // 'R:scalar' if $r && $r->{op} eq 'Ref' && $sig eq '$';
        return $sig eq '$' ? 'R:scalar' : $s->_container( $g, $n, $sig eq '%' ? 'hash' : 'array' );
    }
    return undef;
}

# _container($g, $c, $kind) -> an aggregate's source, or the class of one
# through a reference.
sub _container ( $s, $g, $c, $kind ) {
    return "R:$kind" unless $c;
    if ( $c->{op} eq 'Ref' ) { my $t = $s->node( $g, $c->{inputs}[0] ); my $k = $t ? $s->src( $g, $t ) : undef; return $k if defined $k && $k =~ /\Aagg:/ }
    if ( $c->{op} eq 'PostfixDeref' ) {
        my $r = $s->node( $g, $c->{inputs}[0] );
        if ( $r && $r->{op} eq 'Ref' ) { my $k = $s->src( $g, $s->node( $g, $r->{inputs}[0] ) ); return $k if defined $k && $k =~ /\Aagg:/ }
        return "R:$kind";
    }
    my $k = $s->src( $g, $c );
    return defined $k && $k =~ /\Aagg:/ ? $k : "R:$kind";
}

# referenced($g, $source) -> a reference or a closure may reach this source: a
# package or field one always; a `my` one where the wire takes a Ref of it or
# a closure captures it. (A captured `my` is still a LexicalAccess in its maker's
# graph, beside the MakeCell: no Ref names it -- audit 4, X5.)
sub referenced ( $s, $source ) {
    return 1 unless $source =~ /\|/;    # (a package, field or shared one: any reference)
    $s->{refd} //= do {
        my %r;
        for my $g ( $s->graphs ) {
            for my $n ( values $s->{by}{$g}->%* ) {
                if ( $n->{op} eq 'Ref' ) {
                    # (a reference to an element reaches its container's
                    # elements: the key is the container, as it is looked up)
                    my $k = $s->src( $g, $s->node( $g, $n->{inputs}[0] ) );
                    $r{ $k =~ s/\Aelem://r =~ s/#.*\z//r } = 1 if defined $k;
                }
                for my $c ( $n->{op} eq 'MakeCell' ? _f($n)->{cell_name} : $n->{op} eq 'AnonSub' ? ( _f($n)->{captures} // [] )->@* : () ) {
                    next unless defined $c && $c =~ /\A([\$\@%])(.+)\z/;
                    $r{ $1 eq '$' ? "my|$g|\$$2" : "agg:$1|$g|$2" } = 1;
                }
            }
        }
        \%r;
    };
    return $s->{refd}{ $source =~ s/\Aelem://r =~ s/#.*\z//r } ? 1 : 0;
}

# effects($g, $n, $read_at) -> what the memory version $n may store: [sources],
# or ['any']. $read_at: the version a read stands at, for stored_between.
sub effects ( $s, $g, $n, $read_at = undef ) {
    return [] unless $n && ( $n->{mem_out} || $n->{op} =~ /\A(?:EntryWrite|CellWrite|Delete|ElemRestore)\z/ );
    if ( is_sub_call($n) ) {
        my $t = $s->callees( $g, $n ) or return ['any'];
        my %w;
        for my $h (@$t) { my $hw = $s->writes($h); return ['any'] if $hw->{any}; %w = ( %w, $hw->%* ) }
        return [ keys %w ];
    }
    my $op = $n->{op};
    # (A `local` BINDS THE NAME TO A NEW SCALAR, and its restore binds the old
    # one back: neither stores a scalar's value. A store by the name after a
    # `local` of it, on one chain with no restore between, stores the new one
    # -- which a read at or after that `local` reads: sixth final audit, U17,
    # `f(local($x), $x = 9)` is `9 9`.)
    return [] if $op eq 'EntryWrite' && ( _f($n)->{local} || _f($n)->{binds} );
    if ( $op eq 'EntryWrite' && ( my $k = $s->src( $g, $s->node( $g, $n->{inputs}[0] ) ) ) ) {
        for ( my ( $v, $i ) = ( $n->{mem_in}, 0 ); defined $v && $i < 100000; $i++ ) {
            last if defined $read_at && $v == $read_at;
            my $vn = $s->node( $g, $v ) or last;
            last if $vn->{op} =~ /\A(?:Phi|MemStart)\z/ || is_sub_call($vn);
            if ( $vn->{op} eq 'EntryWrite' && ( _f($vn)->{local} || _f($vn)->{binds} )
                && ( $s->src( $g, $s->node( $g, $vn->{inputs}[0] ) ) // '' ) eq $k ) {
                return [] if _f($vn)->{local};
                last;
            }
            $v = $vn->{mem_in};
        }
    }
    # (a LocalAlias binds `$_` to an element: a store of $_ only)
    return [ '$main::' . ( _f($n)->{name} // '_' ) ] if $op eq 'LocalAlias';
    my @t = $op eq 'Assign' ? ( _f($n)->{record} ? () : $n->{inputs}->@[ 0 .. ( _f($n)->{targets} // 1 ) - 1 ] )
          : $op =~ /\A(?:EntryWrite|CellWrite|Delete|ElemRestore)\z/ ? ( $n->{inputs}[0] )
          # (memory versions that store nothing a value is read from)
          : $op =~ /\A(?:Ref|MakeCell|Transliterate|RegexSubst|RegexMatch|Bless|Exc|Unwind|Return|MemStart|Phi|Loop|Region|Start|Subscript|PostfixDeref|Exists|Count|EntryDef|LexicalAccess|FieldAccess|CellRead|RefType|Coerce|Slice|Keys)\z/ ? ()   # (a read pinned where it stands is a version that stores nothing)
          : $op eq 'ArrayLiteral' ? ()
          : $op eq 'Call' && ( _f($n)->{name} // '' ) =~ /\A(?:bless|print|say|prtf|warn|die)\z/ ? ()
          # (a container op stores its container; a builtin the effect table
          # says stores its operands, those -- B::SoN::EffectTable)
          : $op eq 'Call' && ( _f($n)->{name} // '' ) =~ /\A(?:push|unshift|pop|shift|splice|set_arylen)\z/ ? ( $n->{inputs}[0] )
          : $op eq 'Call' && B::SoN::EffectTable::stores_operands( _f($n)->{name} )
            ? do { my $which = B::SoN::EffectTable::stores_operands( _f($n)->{name} );
                   $which eq 'all' ? ( $n->{inputs} // [] )->@* : $which eq 'first' ? $n->{inputs}[0] : $n->{inputs}[1] }
          : grep { defined && !ref } ( $n->{inputs} // [] )->@*;
    my @e;
    for my $t ( grep { defined && !ref } @t ) {
        my $tn = $s->node( $g, $t ) or next;
        my $k = $s->src( $g, $tn );
        if ( !defined $k ) {
            # (a captured cell, by its handle: any cell; any other target the
            # wire does not name: anything)
            if ( $tn->{op} =~ /\A(?:CellParam|MakeCell)\z/ ) { push @e, 'cell:'; next }
            next if $tn->{op} eq 'Constant';
            return ['any'];
        }
        push @e, $k;
        # (a store into an aggregate as a whole reaches its elements -- not a
        # push or unshift: an element perl pushed is the scalar it was, its
        # value untouched. A pop, shift, splice or `$#a =` frees what it
        # removes -- perl reads undef through the alias -- so they do.)
        push @e, "elem:$k" if $k =~ /\Aagg:/
            && !( $op eq 'Call' && ( _f($n)->{name} // '' ) =~ /\A(?:push|unshift)\z/ );
    }
    return \@e;
}

# callees($g, $call) -> [graph names] the call may run, or undef for one the
# wire cannot tell (a code value, a method of a name no sub has, a dynamic one).
sub callees ( $s, $g, $c ) {
    my ( $k, $name ) = ( _f($c)->{dispatch_kind} // '', _f($c)->{name} // '' );
    return $s->{g}{$name} ? [$name] : undef if $k eq 'direct';
    if ( $k eq 'method' ) {
        # (by the name after the last `::`; a qualified method name is matched whole)
        unless ( $s->{named} ) { push $s->{named}{ s/\A.*:://sr }->@*, $_ for grep { /::/ } keys $s->{g}->%* }
        my @t = $name =~ /:/ ? grep { /::\Q$name\E\z/ } keys $s->{g}->%* : ( $s->{named}{$name} // [] )->@*;
        return @t ? \@t : undef;
    }
    return undef;
}

# callers($h) -> ( [ graph, call ] ... ): the calls that may run sub $h
sub callers ( $s, $h ) {
    unless ( $s->{callers} ) {
        $s->{callers} = {};
        for my $g ( $s->graphs ) {
            for my $c ( grep { is_sub_call($_) } $s->nodes($g) ) { push $s->{callers}{$_}->@*, [ $g, $c ] for ( $s->callees( $g, $c ) // [] )->@* }
        }
    }
    return ( $s->{callers}{$h} // [] )->@*;
}

# writes($h) -> { source => 1 } a sub may store, through every call it makes
# (closed over the wire), or { any => 1 }.
sub writes ( $s, $h, $seen = {} ) {
    return $s->{writes}{$h} if $s->{writes}{$h};
    return {} if $seen->{$h}++;
    my %w;
    for my $n ( values $s->{by}{$h}->%* ) {
        if ( is_sub_call($n) ) {
            # (UNIVERSAL's can, isa, DOES and VERSION store nothing, where no
            # sub of the program has the name)
            next if ( _f($n)->{dispatch_kind} // '' ) eq 'method' && ( _f($n)->{name} // '' ) =~ /\A(?:can|isa|DOES|VERSION)\z/
                && !$s->callees( $h, $n );
            my $t = $s->callees( $h, $n ) or return $s->{writes}{$h} = { any => 1 };
            for my $c (@$t) { my $cw = $s->writes( $c, $seen ); return $s->{writes}{$h} = { any => 1 } if $cw->{any}; %w = ( %w, $cw->%* ) }
            next;
        }
        for my $e ( $s->effects( $h, $n )->@* ) {
            return $s->{writes}{$h} = { any => 1 } if $e eq 'any';
            # (a `my` of the callee's own is no one else's: not its caller's)
            next if $e =~ /\|\Q$h\E\|/;
            $w{$e} = 1;
        }
    }
    # (a sub's own @_ stores are its caller's variables: P stays P)
    return $s->{writes}{$h} = \%w;
}

# conflict($source, $effect) -> may a store to $effect reach $source? FAIL
# CLOSED: "no" only for a pair listed below as two different storages; any
# pair the table does not list may conflict (audit 4, X5: it ended "no").
sub conflict ( $s, $src, $e ) {
    # (a `my` no reference reaches and no closure captures is stored only by
    # name: code the wire cannot see cannot name it)
    return 0 if $e eq 'any' && $src =~ /\Amy\|/ && !$s->referenced($src);
    # (an element of the caller's own @_ is an alias of a variable this
    # graph cannot name: any store may be to it)
    return 1 if $e eq 'any' || $e eq $src || $e eq 'P' || $src eq 'P';
    # (two elements of one container at different constant indices)
    if ( $src =~ /\Aelem:(.*)#(.*)\z/ ) {
        my ( $c, $i ) = ( $1, $2 );
        return 0 if $e =~ /\Aelem:\Q$c\E#(.*)\z/ && $1 ne $i;
        return 1 if $e eq "elem:$c";
        $src = "elem:$c";
    }
    elsif ( $src =~ /\Aelem:/ && $e =~ /\Aelem:(.*)#/ ) { $e = "elem:$1" }
    return 1 if $e eq $src;
    return 1 if $src =~ /\Acell:/;    # (a captured cell: any store we cannot name)
    my $kind = sub ($k) {
        return 'scalar' if $k =~ /\A(?:\$|my[:|]|cell:|F:\$|R:scalar)/ || $k =~ /\Aelem:/;
        return $1 if $k =~ /\AR:(\w+)/;
        return $k =~ /\Aagg:\@/ ? 'array' : $k =~ /\Aagg:%/ ? 'hash' : '?';
    };
    # (a scalar through a reference: any scalar a reference reaches, an
    # element too; an aggregate as a whole holds such elements)
    if ( $e eq 'R:scalar' ) { return $s->referenced($src) }
    if ( $src eq 'R:scalar' ) { return $e =~ /\A(?:\$|my[:|]|F:\$|elem:)/ ? $s->referenced($e) : 1 }
    # an element: its container stored as a whole, or one through a reference of its kind
    if ( $src =~ /\Aelem:(.*)\z/ ) {
        my $c = $1;
        # (the container stored as a whole is named with its elements, `elem:`
        # beside it, where the store reaches them: the name alone is a reshape
        # that leaves them -- a push)
        return 0 if $e eq $c;
        if ( $e =~ /\AR:(array|hash)\z/ ) {
            my $want = $1;
            return 1 unless $c =~ /\Aagg:/;
            return 0 unless ( $c =~ /\Aagg:\@/ ? 'array' : 'hash' ) eq $want;
            return $s->referenced($src);
        }
        # (a captured variable's cell: this container, where a closure captures it)
        return $c =~ /\Aagg:[\@%]\|/ ? $s->referenced($src) : 0 if $e =~ /\Acell:/;
        # (a named scalar, another named container or an element of one:
        # other storage than an element of this one)
        return 0 if $c =~ /\Aagg:/ && $e =~ /\A(?:\$|my[:|]|F:\$|agg:|elem:agg:)/;
        return 1;
    }
    # (a captured variable's cell, by its handle: a `my` some closure captures)
    if ( $e =~ /\Acell:/ ) {
        return $s->referenced($src) if $src =~ /\A(?:my\||agg:[\@%]\|)/;
        return 0 if $src =~ /\A(?:\$|F:)/ || $src =~ /\Aagg:[\@%][^|]/;
        return 1;
    }
    # (an aggregate as a whole: an element store reaches it; one through a
    # reference of its kind where a reference reaches it)
    if ( $src =~ /\Aagg:/ ) {
        return 1 if $e =~ /\Aelem:\Q$src\E(?:#|\z)/;
        return $kind->($e) eq $kind->($src) ? $s->referenced($src) : 0 if $e =~ /\AR:/;
    }
    if ( $src =~ /\AR:(array|hash)\z/ ) {
        my $want = $1;
        return 0 if $e =~ /\A(?:\$|my[:|]|F:\$)/;    # (a named scalar is no element)
        return $kind->($e) eq $want ? $s->referenced($e) : 0 if $e =~ /\Aagg:/;
        return 1;
    }
    # TWO DIFFERENT NAMED STORAGES: a package, `my` or field scalar or an
    # aggregate, each by its own name (equal names returned above), and one
    # beside an element of a named container (its own returned above).
    my $named = qr/\A(?:\$|my[:|]|F:|agg:)/;
    return 0 if $src =~ $named && ( $e =~ $named || $e =~ /\Aelem:agg:/ );
    # (a store through an array or hash reference is to an aggregate or an
    # element: a named scalar is neither)
    return 0 if $src =~ /\A(?:\$|my[:|]|F:\$)/ && $e =~ /\AR:(?:array|hash)\z/;
    return 1;
}

# args_escape($h) -> the sub hands @_ on, takes a reference into it, or stores
# through it: an argument it is passed is not private, wherever it reads it.
sub args_escape ( $s, $h ) {
    return $s->{escape}{$h} //= do {
        my $esc = 0;
        # (`&g;` hands its @_ on as it stands, with no input that says so)
        $esc = 1 if grep { $_->{op} eq 'Call' && _f($_)->{shares_args} } values $s->{by}{$h}->%*;
        for my $n ( values $s->{by}{$h}->%* ) {
            next unless $n->{op} eq 'ArgsSource';
            for my $u ( $s->consumers( $h, $n ) ) {
                if ( $u->{op} eq 'Subscript' && ( $u->{inputs}[0] // -1 ) == $n->{id} ) {
                    # (an element of @_: read, fine; stored, referenced or handed on, not)
                    for my $v ( $s->consumers( $h, $u ) ) {
                        my $tgt = $v->{op} eq 'Assign' && !_f($v)->{record}
                            && grep { defined && !ref && $_ == $u->{id} } $v->{inputs}->@[ 0 .. ( _f($v)->{targets} // 1 ) - 1 ];
                        $esc = 1 if $tgt || $v->{op} eq q{Ref} || _f($u)->{place}
                            || $v->{mem_out} && grep { $_ eq 'P' } $s->effects( $h, $v )->@*;
                    }
                    next;
                }
                next if $u->{op} eq 'Assign' && _f($u)->{record};
                next if $u->{op} eq 'Count';
                $esc = 1;
            }
        }
        $s->{writes_args}{$h} = $esc;
        $esc;
    };
}

# arg_private($g, $call, $i) -> undef when the call's input $i, carried as a
# value, is private; else why not (a string). The input names its source.
sub arg_private ( $s, $g, $c, $i, $src = undef ) {
    my $a = $s->node( $g, $c->{inputs}[$i] ) or return 'no input';
    $src //= $s->src( $g, $a ) // return 'names no source';
    my $t = $s->callees( $g, $c ) or return 'a call of no sub the wire holds';
    for my $h (@$t) {
        return "$h hands \@_ on, takes a reference into it or stores through it" if $s->args_escape($h);
        # (each read of @_ at a version: $_[N], a shift, a list assign of it)
        my %args = ( $s->{args_of}{$h} //= { map { ( $_->{id} => 1 ) } grep { $_->{op} eq 'ArgsSource' } values $s->{by}{$h}->%* } )->%* or next;
        for my $r ( grep { defined $_->{mem_in} && grep { defined && !ref && $args{$_} } ( $_->{inputs} // [] )->@* } values $s->{by}{$h}->%* ) {
            my $why = $s->stored_between( $h, $r->{mem_in}, undef, $src );
            return "$h reads \@_ after $why" if $why;
        }
        # (a record of @_ reads it at entry: nothing between)
    }
    return undef;
}

# reaches($g, $from, $to) -> $to is on every way back along the memory chain
# from $from (a version the walk made before it, with no merge between).
sub reaches ( $s, $g, $from, $to ) {
    for ( my ( $v, $n ) = ( $from, 0 ); defined $v && $n < 100000; $n++ ) {
        return 1 if $v == $to;
        my $vn = $s->node( $g, $v ) or return 0;
        return 0 if $vn->{op} eq 'Phi' || $vn->{op} eq 'MemStart';
        $v = $vn->{mem_in};
    }
    return 0;
}

# stored_between($g, $from, $to, $src) -> undef when no version on the memory
# chain back from $from (inclusive) to $to (exclusive; undef: the graph's
# MemStart) may store $src; else the node that may (a string).
sub stored_between ( $s, $g, $from, $to, $src ) {
    my ( @q, %seen ) = ($from);
    while ( defined( my $v = shift @q ) ) {
        next if $seen{$v}++;
        next if defined $to && $v == $to;
        my $vn = $s->node( $g, $v ) or next;
        next if $vn->{op} eq 'MemStart';
        for my $e ( $s->effects( $g, $vn, $to )->@* ) {
            return "$vn->{op}#$v may store it ($e)" if $s->conflict( $src, $e );
        }
        push @q, $vn->{op} eq 'Phi' ? grep { defined && !ref } $vn->{inputs}->@* : grep { defined } $vn->{mem_in};
    }
    return undef;
}

1;
