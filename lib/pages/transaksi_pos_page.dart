// Layar Transaksi Kasir POS (Point of Sale) & Keranjang Belanja Dinamis SmartKasir
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../helpers/database_helper.dart';
import '../models/produk.dart';
import '../models/pelanggan.dart';
import '../models/cart_item.dart';
import '../models/transaksi.dart';

class TransaksiPosPage extends StatefulWidget {
  const TransaksiPosPage({super.key});

  @override
  State<TransaksiPosPage> createState() => _TransaksiPosPageState();
}

class _TransaksiPosPageState extends State<TransaksiPosPage> {
  // Format mata uang Rupiah
  final _currency = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  // Data Sesi Kasir & Pelanggan
  int _activeCashierId = 1;
  String _activeCashierName = 'Ahmad Kasir';
  List<Pelanggan> _daftarPelanggan = [];
  Pelanggan? _pelangganTerpilih;

  // Filter Kategori & Pencarian
  int _kategoriTerpilih = 0;
  final List<String> _kategoriList = ['Semua', 'Makanan', 'Minuman', 'Snack'];
  final _searchController = TextEditingController();
  String _keywordPencarian = '';

  // Data Produk dari SQLite
  late Future<List<Produk>> _produkFuture;

  // State Keranjang Belanja Dinamis (In-Memory Cart State)
  final Map<int, CartItem> _cart = {};

  // Perhitungan Akumulasi Keranjang + Live Tweak 1 (Diskon Member CRM 5%)
  bool get _isMember => _pelangganTerpilih != null;

  int get _totalItemCart =>
      _cart.values.fold(0, (sum, item) => sum + item.kuantiti);

  double get _subtotalCart =>
      _cart.values.fold(0.0, (sum, item) => sum + item.subtotal);

  double get _diskonMember => _isMember ? (_subtotalCart * 0.05) : 0.0;

  double get _totalBelanjaCart => _subtotalCart - _diskonMember;

  @override
  void initState() {
    super.initState();
    _muatSesiKasirDanPelanggan();
    _muatKatalogProduk();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Memuat data kasir aktif dari SharedPreferences dan daftar pelanggan dari SQLite
  Future<void> _muatSesiKasirDanPelanggan() async {
    final prefs = await SharedPreferences.getInstance();
    final pelangganList = await DatabaseHelper.instance.getAllPelanggan();
    setState(() {
      _activeCashierId = prefs.getInt('id_kasir_aktif') ?? 1;
      _activeCashierName = prefs.getString('nama_kasir_aktif') ?? 'Ahmad Kasir';
      _daftarPelanggan = pelangganList;
    });
  }

  // Memuat katalog produk dari basis data SQLite
  void _muatKatalogProduk() {
    setState(() {
      if (_keywordPencarian.isNotEmpty) {
        _produkFuture = DatabaseHelper.instance.searchProduk(_keywordPencarian);
      } else {
        _produkFuture = DatabaseHelper.instance.getProdukByKategori(
          _kategoriList[_kategoriTerpilih],
        );
      }
    });
  }

  // Menambahkan produk ke dalam keranjang dengan proteksi stok fisik
  void _tambahKeCart(Produk produk) {
    if (produk.stok <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stok ${produk.nama} habis!'),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 1),
        ),
      );
      return;
    }

    setState(() {
      if (_cart.containsKey(produk.id)) {
        final item = _cart[produk.id]!;
        if (!item.tambahKuantiti()) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Stok tidak mencukupi! Maksimal ${produk.nama} hanya ${produk.stok} unit.',
              ),
              backgroundColor: Colors.orange.shade800,
              duration: const Duration(seconds: 1),
            ),
          );
        }
      } else {
        _cart[produk.id!] = CartItem(produk: produk, kuantiti: 1);
      }
    });
  }

  // Mengurangi kuantiti atau menghapus item dari keranjang
  void _kurangiDariCart(int idProduk) {
    setState(() {
      if (_cart.containsKey(idProduk)) {
        final item = _cart[idProduk]!;
        if (item.kuantiti > 1) {
          item.kurangiKuantiti();
        } else {
          _cart.remove(idProduk);
        }
      }
    });
  }

  // Menghapus item tertentu dari keranjang
  void _hapusItemCart(int idProduk) {
    setState(() {
      _cart.remove(idProduk);
    });
  }

  // Mengosongkan keranjang belanja
  void _resetCart() {
    setState(() {
      _cart.clear();
      _pelangganTerpilih = null;
    });
  }

  // Live Tweak 3: Format Teks Struk Thermal 58mm
  String _buatTeksStrukThermal({
    required String nomorFaktur,
    required String waktu,
    required String namaPelanggan,
    required List<DetailTransaksi> items,
    required double subtotal,
    required double diskon,
    required double totalAkhir,
    required double bayar,
    required double kembali,
    required String metode,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('================================');
    buffer.writeln('       TOKO SMARTKASIR          ');
    buffer.writeln('   Politeknik Negeri Banjarmasin');
    buffer.writeln('================================');
    buffer.writeln('No Faktur : $nomorFaktur');
    buffer.writeln('Waktu     : $waktu');
    buffer.writeln('Kasir     : $_activeCashierName');
    buffer.writeln('Pelanggan : $namaPelanggan');
    buffer.writeln('Metode    : $metode');
    buffer.writeln('--------------------------------');
    for (final d in items) {
      buffer.writeln(d.namaProduk);
      buffer.writeln(
        '  ${d.jumlahQty} x ${_currency.format(d.hargaSatuan)} = ${_currency.format(d.subtotal)}',
      );
    }
    buffer.writeln('--------------------------------');
    buffer.writeln('Subtotal  : ${_currency.format(subtotal)}');
    if (diskon > 0) {
      buffer.writeln('Diskon 5% : -${_currency.format(diskon)}');
    }
    buffer.writeln('TOTAL     : ${_currency.format(totalAkhir)}');
    buffer.writeln('Bayar     : ${_currency.format(bayar)}');
    buffer.writeln('Kembali   : ${_currency.format(kembali)}');
    buffer.writeln('================================');
    buffer.writeln(' Terima Kasih Atas Kunjungan Anda');
    buffer.writeln('================================');
    return buffer.toString();
  }

  // Live Tweak 3: Buka Versi Cetak / Simpan PDF di Browser
  Future<void> _cetakStrukPdf({
    required String nomorFaktur,
    required String waktu,
    required String namaPelanggan,
    required List<DetailTransaksi> items,
    required double subtotal,
    required double diskon,
    required double totalAkhir,
    required double bayar,
    required double kembali,
    required String metode,
  }) async {
    final rowsHtml =
        items
            .map(
              (d) => '''
          <tr>
            <td>${d.namaProduk}<br><small>${d.jumlahQty} x ${_currency.format(d.hargaSatuan)}</small></td>
            <td style="text-align:right;">${_currency.format(d.subtotal)}</td>
          </tr>
        ''',
            )
            .join();

    final diskonHtml =
        diskon > 0
            ? '<tr><td>Diskon Member CRM (5%)</td><td style="text-align:right;color:green;">-${_currency.format(diskon)}</td></tr>'
            : '';

    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Struk $nomorFaktur</title>
  <style>
    body { font-family: 'Courier New', monospace; width: 300px; margin: 20px auto; color: #111; }
    h2, p { text-align: center; margin: 4px 0; }
    hr { border: 1px dashed #444; }
    table { width: 100%; font-size: 13px; border-collapse: collapse; }
    td { padding: 4px 0; vertical-align: top; }
    .bold { font-weight: bold; }
    @media print { .no-print { display: none; } }
  </style>
</head>
<body onload="window.print()">
  <h2>SMARTKASIR POS</h2>
  <p>Banjarmasin - Kalimantan Selatan</p>
  <hr>
  <table>
    <tr><td>Faktur</td><td style="text-align:right;">$nomorFaktur</td></tr>
    <tr><td>Waktu</td><td style="text-align:right;">$waktu</td></tr>
    <tr><td>Kasir</td><td style="text-align:right;">$_activeCashierName</td></tr>
    <tr><td>Pelanggan</td><td style="text-align:right;">$namaPelanggan</td></tr>
    <tr><td>Metode</td><td style="text-align:right;">$metode</td></tr>
  </table>
  <hr>
  <table>$rowsHtml</table>
  <hr>
  <table>
    <tr><td>Subtotal</td><td style="text-align:right;">${_currency.format(subtotal)}</td></tr>
    $diskonHtml
    <tr class="bold"><td>TOTAL</td><td style="text-align:right;">${_currency.format(totalAkhir)}</td></tr>
    <tr><td>Bayar</td><td style="text-align:right;">${_currency.format(bayar)}</td></tr>
    <tr class="bold"><td>Kembali</td><td style="text-align:right;">${_currency.format(kembali)}</td></tr>
  </table>
  <hr>
  <p>Terima kasih telah berbelanja!</p>
  <p class="no-print"><button onclick="window.print()">Cetak / Simpan PDF</button></p>
</body>
</html>
''';

    final uri = Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8);
    await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Transaksi Kasir POS'),
        centerTitle: true,
        actions: [
          if (_cart.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: 'Kosongkan Keranjang',
              onPressed: () {
                showDialog(
                  context: context,
                  builder:
                      (ctx) => AlertDialog(
                        title: const Text('Kosongkan Keranjang?'),
                        content: const Text(
                          'Seluruh barang belanjaan di keranjang akan dihapus.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Batal'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red,
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _resetCart();
                            },
                            child: const Text(
                              'Kosongkan',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                );
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // 1. BILAH INFO SESI KASIR BERTUGAS & PILIHAN MEMBER PELANGGAN
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.white,
            child: Column(
              children: [
                Row(
                  children: [
                    // Info Kasir Aktif
                    Expanded(
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: const Color(
                              0xFF1E3A8A,
                            ).withValues(alpha: 0.1),
                            child: const Icon(
                              Icons.badge_outlined,
                              size: 18,
                              color: Color(0xFF1E3A8A),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Kasir Bertugas:',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Colors.grey,
                                  ),
                                ),
                                Text(
                                  _activeCashierName,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1E3A8A),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Dropdown Pilihan Pelanggan CRM
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color:
                                _isMember
                                    ? Colors.green.shade600
                                    : Colors.grey.shade300,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<Pelanggan?>(
                            value: _pelangganTerpilih,
                            isExpanded: true,
                            hint: const Text(
                              'Pelanggan Umum',
                              style: TextStyle(fontSize: 12),
                            ),
                            items: [
                              const DropdownMenuItem<Pelanggan?>(
                                value: null,
                                child: Text(
                                  'Pelanggan Umum',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                              ..._daftarPelanggan.map(
                                (p) => DropdownMenuItem<Pelanggan?>(
                                  value: p,
                                  child: Text(
                                    '${p.namaPelanggan} (${p.kodePelanggan})',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              setState(() => _pelangganTerpilih = val);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // Live Tweak 1: Banner Info Diskon Member CRM 5%
                if (_isMember)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.discount_outlined,
                          size: 15,
                          color: Colors.green.shade800,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Diskon Khusus Member CRM 5% aktif untuk ${_pelangganTerpilih!.namaPelanggan}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.green.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // 2. KOTAK PENCARIAN PRODUK
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Cari barang atau scan SKU...',
                prefixIcon: const Icon(
                  Icons.search,
                  size: 20,
                  color: Color(0xFF1E3A8A),
                ),
                suffixIcon:
                    _keywordPencarian.isNotEmpty
                        ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _keywordPencarian = '';
                              _muatKatalogProduk();
                            });
                          },
                        )
                        : null,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _keywordPencarian = val;
                  _muatKatalogProduk();
                });
              },
            ),
          ),

          // 3. FILTER KATEGORI PRODUK
          SizedBox(
            height: 38,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _kategoriList.length,
              itemBuilder: (context, index) {
                final isSelected = _kategoriTerpilih == index;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_kategoriList[index]),
                    selected: isSelected,
                    selectedColor: const Color(0xFF1E3A8A),
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.black87,
                      fontSize: 11,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _kategoriTerpilih = index;
                          _searchController.clear();
                          _keywordPencarian = '';
                        });
                        _muatKatalogProduk();
                      }
                    },
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),

          // 4. GRID KATALOG PRODUK DARI SQLITE
          Expanded(
            child: FutureBuilder<List<Produk>>(
              future: _produkFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('Terjadi kesalahan: ${snapshot.error}'),
                  );
                }
                final produkList = snapshot.data ?? [];
                if (produkList.isEmpty) {
                  return const Center(child: Text('Katalog barang kosong'));
                }

                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 185,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: produkList.length,
                  itemBuilder: (context, index) {
                    final p = produkList[index];
                    final inCartQty = _cart[p.id]?.kuantiti ?? 0;
                    final isOutOfStock = p.stok <= 0;
                    // Live Tweak 2: Deteksi stok menipis < 5
                    final isLowStock = p.stok > 0 && p.stok < 5;

                    return Card(
                      elevation: 1,
                      color: isOutOfStock ? Colors.grey.shade100 : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color:
                              inCartQty > 0
                                  ? const Color(0xFF1E3A8A)
                                  : (isLowStock
                                      ? Colors.orange.shade400
                                      : Colors.transparent),
                          width: (inCartQty > 0 || isLowStock) ? 1.5 : 0,
                        ),
                      ),
                      child: InkWell(
                        onTap: isOutOfStock ? null : () => _tambahKeCart(p),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  // Badge Kategori
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade50,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      p.kategori,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.blue.shade900,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  // Badge Jumlah di Keranjang
                                  if (inCartQty > 0)
                                    CircleAvatar(
                                      radius: 11,
                                      backgroundColor: const Color(0xFF1E3A8A),
                                      child: Text(
                                        '$inCartQty',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              // Nama Produk
                              Text(
                                p.nama,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color:
                                      isOutOfStock
                                          ? Colors.grey
                                          : Colors.black87,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const Spacer(),
                              // Harga Jual
                              Text(
                                _currency.format(p.hargaJual),
                                style: const TextStyle(
                                  color: Color(0xFF1E3A8A),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 4),
                              // Live Tweak 2: Badge Indikator Stok & Peringatan Menipis < 5
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isOutOfStock
                                          ? Colors.red.shade50
                                          : (isLowStock
                                              ? Colors.orange.shade50
                                              : Colors.green.shade50),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isOutOfStock
                                          ? Icons.cancel_outlined
                                          : (isLowStock
                                              ? Icons.warning_amber_rounded
                                              : Icons.inventory_2_outlined),
                                      size: 12,
                                      color:
                                          isOutOfStock
                                              ? Colors.red
                                              : (isLowStock
                                                  ? Colors.orange.shade800
                                                  : Colors.green.shade700),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      isOutOfStock
                                          ? 'Stok Habis'
                                          : (isLowStock
                                              ? 'Menipis: ${p.stok}'
                                              : 'Stok: ${p.stok}'),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color:
                                            isOutOfStock
                                                ? Colors.red
                                                : (isLowStock
                                                    ? Colors.orange.shade900
                                                    : Colors.green.shade800),
                                        fontWeight:
                                            (isOutOfStock || isLowStock)
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),

      // 5. BILAH KERANJANG BAWAH (STICKY BOTTOM CART BAR)
      bottomSheet:
          _cart.isEmpty
              ? null
              : Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, -3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // Info Total Kuantiti & Tagihan
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isMember
                                ? '$_totalItemCart item • Diskon Member 5%'
                                : '$_totalItemCart item dipilih',
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  _isMember
                                      ? Colors.green.shade700
                                      : Colors.grey,
                              fontWeight:
                                  _isMember
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                            ),
                          ),
                          Row(
                            children: [
                              Text(
                                _currency.format(_totalBelanjaCart),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1E3A8A),
                                ),
                              ),
                              if (_isMember) ...[
                                const SizedBox(width: 6),
                                Text(
                                  _currency.format(_subtotalCart),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Tombol Buka Lembar Keranjang Belanja
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E3A8A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.shopping_cart_checkout, size: 20),
                      label: const Text(
                        'Bayar',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: _tampilkanLembarKeranjang,
                    ),
                  ],
                ),
              ),
    );
  }

  // Menampilkan Bottom Sheet Rincian Keranjang Belanja & Form Pembayaran
  void _tampilkanLembarKeranjang() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
                top: 16,
                left: 16,
                right: 16,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Lembar Keranjang
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.shopping_cart_outlined,
                              color: Color(0xFF1E3A8A),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Keranjang Belanja ($_totalItemCart Item)',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const Divider(),

                    // Daftar Item Belanja di Keranjang
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _cart.values.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = _cart.values.elementAt(index);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.produk.nama,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '${_currency.format(item.produk.hargaJual)} x ${item.kuantiti}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey,
                                        ),
                                      ),
                                      Text(
                                        _currency.format(item.subtotal),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1E3A8A),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Tombol Tambah / Kurang / Hapus
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                        color: Colors.red,
                                      ),
                                      onPressed: () {
                                        _kurangiDariCart(item.produk.id!);
                                        setModalState(() {});
                                        setState(() {});
                                        if (_cart.isEmpty) {
                                          Navigator.pop(context);
                                        }
                                      },
                                    ),
                                    Text(
                                      '${item.kuantiti}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                        color: Color(0xFF1E3A8A),
                                      ),
                                      onPressed: () {
                                        _tambahKeCart(item.produk);
                                        setModalState(() {});
                                        setState(() {});
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.grey,
                                        size: 20,
                                      ),
                                      tooltip: 'Hapus Item',
                                      onPressed: () {
                                        _hapusItemCart(item.produk.id!);
                                        setModalState(() {});
                                        setState(() {});
                                        if (_cart.isEmpty) {
                                          Navigator.pop(context);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const Divider(),

                    // Rincian Subtotal & Diskon Member CRM 5%
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Subtotal Belanja:',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        Text(
                          _currency.format(_subtotalCart),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    if (_isMember) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Diskon Member CRM (5%):',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.green.shade700,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '-${_currency.format(_diskonMember)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.green.shade700,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),

                    // Ringkasan Total Belanja
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total Tagihan Belanja:',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          _currency.format(_totalBelanjaCart),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Tombol Lanjut ke Dialog Pembayaran
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E3A8A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          _tampilkanDialogPembayaran();
                        },
                        child: const Text(
                          'Lanjutkan Pembayaran Tunai / QRIS',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Menampilkan Dialog Pembayaran Kasir (Hitung Uang Bayar & Kembalian)
  void _tampilkanDialogPembayaran() {
    final bayarController = TextEditingController();
    double nominalBayar = 0.0;
    String metodePembayaran = 'TUNAI';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final kembali = nominalBayar - _totalBelanjaCart;
            final isLunas = nominalBayar >= _totalBelanjaCart;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Pembayaran Transaksi',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Total Tagihan Box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E3A8A).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total Pembayaran:',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          Text(
                            _currency.format(_totalBelanjaCart),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1E3A8A),
                            ),
                          ),
                          Text(
                            'Pelanggan: ${_pelangganTerpilih?.namaPelanggan ?? "Pelanggan Umum"}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          if (_isMember)
                            Text(
                              'Hemat Diskon Member 5%: ${_currency.format(_diskonMember)}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade700,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Pilihan Metode Bayar
                    Row(
                      children:
                          ['TUNAI', 'QRIS', 'TRANSFER'].map((metode) {
                            final isSel = metodePembayaran == metode;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ChoiceChip(
                                  label: Text(
                                    metode,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color:
                                          isSel ? Colors.white : Colors.black87,
                                    ),
                                  ),
                                  selected: isSel,
                                  selectedColor: const Color(0xFF1E3A8A),
                                  onSelected: (val) {
                                    if (val) {
                                      setDialogState(() {
                                        metodePembayaran = metode;
                                        if (metode != 'TUNAI') {
                                          nominalBayar = _totalBelanjaCart;
                                          bayarController.text =
                                              _totalBelanjaCart
                                                  .toInt()
                                                  .toString();
                                        }
                                      });
                                    }
                                  },
                                ),
                              ),
                            );
                          }).toList(),
                    ),
                    const SizedBox(height: 12),

                    // Input Field Nominal Bayar
                    TextField(
                      controller: bayarController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Nominal Uang Diterima',
                        prefixText: 'Rp',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onChanged: (val) {
                        final parsed = double.tryParse(val) ?? 0.0;
                        setDialogState(() {
                          nominalBayar = parsed;
                        });
                      },
                    ),
                    const SizedBox(height: 8),

                    // Tombol Pecahan Cepat
                    Wrap(
                      spacing: 6,
                      children: [
                        ActionChip(
                          label: const Text(
                            'Uang Pas',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            setDialogState(() {
                              nominalBayar = _totalBelanjaCart;
                              bayarController.text =
                                  _totalBelanjaCart.toInt().toString();
                            });
                          },
                        ),
                        ...[
                          20000,
                          50000,
                          100000,
                        ].where((n) => n >= _totalBelanjaCart).map((nom) {
                          return ActionChip(
                            label: Text(
                              _currency.format(nom),
                              style: const TextStyle(fontSize: 11),
                            ),
                            onPressed: () {
                              setDialogState(() {
                                nominalBayar = nom.toDouble();
                                bayarController.text = nom.toString();
                              });
                            },
                          );
                        }),
                      ],
                    ),
                    const Divider(height: 24),

                    // Tampilan Kembalian
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Uang Kembalian:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          isLunas
                              ? _currency.format(kembali)
                              : 'Kurang ${_currency.format(kembali.abs())}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isLunas ? Colors.green.shade700 : Colors.red,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isLunas ? const Color(0xFF1E3A8A) : Colors.grey,
                  ),
                  onPressed:
                      !isLunas
                          ? null
                          : () async {
                            Navigator.pop(ctx);
                            await _eksekusiSimpanTransaksi(
                              nominalBayar,
                              kembali,
                              metodePembayaran,
                            );
                          },
                  child: const Text(
                    'Selesaikan Transaksi',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Menyimpan transaksi ke SQLite dan memotong stok otomatis
  Future<void> _eksekusiSimpanTransaksi(
    double nominalBayar,
    double kembali,
    String metode,
  ) async {
    try {
      final nomorFaktur = await DatabaseHelper.instance.generateNomorFaktur();
      final now = DateTime.now();
      final nowStr = now.toIso8601String();
      final waktuFormatted = DateFormat('dd/MM/yyyy HH:mm').format(now);
      final namaPelanggan =
          _pelangganTerpilih?.namaPelanggan ?? 'Pelanggan Umum';
      final subtotalSnapshot = _subtotalCart;
      final diskonSnapshot = _diskonMember;
      final totalAkhirSnapshot = _totalBelanjaCart;

      // Buat objek Transaksi Induk
      final trx = Transaksi(
        nomorFaktur: nomorFaktur,
        tanggalTransaksi: nowStr,
        idKaryawan: _activeCashierId,
        idPelanggan: _pelangganTerpilih?.id,
        totalItem: _totalItemCart,
        totalBelanja: totalAkhirSnapshot,
        nominalBayar: nominalBayar,
        nominalKembali: kembali,
        metodePembayaran: metode,
        statusTransaksi: 'SELESAI',
      );

      // Buat list Detail Transaksi
      final details =
          _cart.values.map((item) {
            return DetailTransaksi(
              idTransaksi: 0,
              idProduk: item.produk.id!,
              namaProduk: item.produk.nama,
              hargaSatuan: item.produk.hargaJual,
              jumlahQty: item.kuantiti,
              subtotal: item.subtotal,
            );
          }).toList();

      // Eksekusi ACID Transaction
      await DatabaseHelper.instance.simpanTransaksi(trx, details);

      // Tampilkan Dialog Sukses & Opsi Ekspor Struk Thermal / PDF
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder:
              (ctx) => AlertDialog(
                title: const Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.green, size: 28),
                    SizedBox(width: 8),
                    Text('Transaksi Berhasil!'),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No Faktur: $nomorFaktur',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text('Waktu: $waktuFormatted'),
                    Text('Kasir: $_activeCashierName'),
                    Text('Pelanggan: $namaPelanggan'),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Subtotal:'),
                        Text(_currency.format(subtotalSnapshot)),
                      ],
                    ),
                    if (diskonSnapshot > 0)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Diskon Member 5%:',
                            style: TextStyle(color: Colors.green.shade700),
                          ),
                          Text(
                            '-${_currency.format(diskonSnapshot)}',
                            style: TextStyle(color: Colors.green.shade700),
                          ),
                        ],
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Belanja:'),
                        Text(
                          _currency.format(totalAkhirSnapshot),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Uang Bayar:'),
                        Text(_currency.format(nominalBayar)),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Uang Kembali:'),
                        Text(
                          _currency.format(kembali),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: [
                  // Live Tweak 3: Salin Teks Struk Thermal
                  TextButton.icon(
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Struk Thermal'),
                    onPressed: () {
                      final teks = _buatTeksStrukThermal(
                        nomorFaktur: nomorFaktur,
                        waktu: waktuFormatted,
                        namaPelanggan: namaPelanggan,
                        items: details,
                        subtotal: subtotalSnapshot,
                        diskon: diskonSnapshot,
                        totalAkhir: totalAkhirSnapshot,
                        bayar: nominalBayar,
                        kembali: kembali,
                        metode: metode,
                      );
                      Clipboard.setData(ClipboardData(text: teks));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Format struk thermal berhasil disalin ke clipboard!',
                          ),
                        ),
                      );
                    },
                  ),
                  // Live Tweak 3: Cetak / Simpan PDF
                  OutlinedButton.icon(
                    icon: const Icon(Icons.print_outlined, size: 16),
                    label: const Text('Cetak / PDF'),
                    onPressed: () {
                      _cetakStrukPdf(
                        nomorFaktur: nomorFaktur,
                        waktu: waktuFormatted,
                        namaPelanggan: namaPelanggan,
                        items: details,
                        subtotal: subtotalSnapshot,
                        diskon: diskonSnapshot,
                        totalAkhir: totalAkhirSnapshot,
                        bayar: nominalBayar,
                        kembali: kembali,
                        metode: metode,
                      );
                    },
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E3A8A),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _resetCart();
                      _muatKatalogProduk();
                    },
                    child: const Text(
                      'Transaksi Baru',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan transaksi: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}
