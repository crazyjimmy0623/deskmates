// The words people read, in English. The game's data (station, stage, item and achievement names, and what
// the characters say on their own) is written in Chinese, the same text on both platforms; its English is
// looked up here when it is shown. A copy of the Mac's table (mac/Sources/DeskArt/Words.swift): keep the two
// the same (scripts/words.test.js checks).
// Loaded by the main process (require) and by renderers (<script>, exposes window.Words).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Words = factory();
})(typeof self !== 'undefined' ? self : this, () => {
  const TABLE = {
    // Stations
    寫程式: 'Coding', 下指令: 'Running commands', 閱讀: 'Reading', 上網: 'Browsing', 寫作: 'Writing', 畫畫: 'Drawing',
    玩遊戲: 'Gaming', 聽音樂: 'Listening to music', 聊天: 'Chatting', 開會: 'Meeting', 等待: 'Waiting', 休息: 'Resting', 喝咖啡: 'Coffee',
    // Rarity
    初始: 'Starter', 普通: 'Common', 稀有: 'Rare', 史詩: 'Epic', 傳說: 'Legendary', 秘密: 'Secret',
    // The unlock route's stops (Catalog.stages)
    起步: 'First Steps', 庭院小物: 'Garden Bits', 文青書房: 'Study', 屋頂與外牆: 'Rooftops', 庭院進階: 'Big Garden', 遊戲間: 'Game Room',
    水邊: 'Waterside', 魔法與冬天: 'Magic & Winter', 收藏: 'Showcase', 傳說角色: 'Legends',
    // Characters
    上班族: 'Office Worker', '準時打卡，偶爾摸魚': 'Clocks in on time, slacks off now and then',
    研究員: 'Researcher', '把 bug 變成 feature': 'Turns bugs into features',
    貓貓: 'Kitty', 會踩鍵盤: 'Walks on the keyboard',
    機器人: 'Robot', '嗶嗶，任務完成': 'Beep beep, task complete',
    暴走機器人: 'Rogue Robot', 不要惹它: "Don't provoke it",
    小騎士: 'Little Knight', '數字地下城來的，白盔 T 面罩': 'From Number Dungeon: white helm, T-shaped visor',
    忍者: 'Ninja', '悄悄地 commit': 'Commits quietly',
    廚師: 'Chef', 義大利麵程式碼專家: 'Spaghetti code specialist',
    太空人: 'Astronaut', 在雲端工作: 'Works in the cloud',
    冷酷吉米: 'Cool Jimmy', '白盔白身、紅披風，話不多': "White helm, white armor, red cape. Doesn't say much",
    米亞: 'Mia', '《怪物食光》來的，護目鏡不離身': 'From Monster Meal Time, never without her goggles',
    邦邦: 'Bunbun', '《怪物食光》來的，湯勺拿在手上': 'From Monster Meal Time, ladle in hand',
    你: 'You', 'AI 夥伴': 'AI Mate', 我的角色: 'My Character',
    // Accessories
    派對帽: 'Party Hat', 小花: 'Flower', 眼鏡: 'Glasses', 蝴蝶結: 'Bow', 耳機: 'Headphones', 墨鏡: 'Sunglasses', 光環: 'Halo', 'VR 眼鏡': 'VR Headset',
    聖誕帽: 'Santa Hat', 麋鹿角: 'Reindeer Antlers',
    // Floors
    金屬網格: 'Metal Grid', 霓虹地磚: 'Neon Tiles', 木地板: 'Wood Floor', 磁磚: 'Tiles', 地毯: 'Carpet', 石磚: 'Stone Bricks', 大理石: 'Marble',
    紅陶磚: 'Terracotta', 木棧板: 'Decking', 沙灘: 'Sand', 星星地毯: 'Star Carpet', 草地: 'Grass',
    // Walls
    酒紅牆: 'Wine Wall', 霓虹金屬牆: 'Neon Metal Wall', 米色牆: 'Beige Wall', 紅磚牆: 'Red Brick Wall', 深藍牆: 'Navy Wall', 薄荷牆: 'Mint Wall',
    木板牆: 'Plank Wall', 竹牆: 'Bamboo Wall', 圓木牆: 'Log Wall', 石牆: 'Stone Wall', 玻璃溫室: 'Glass Greenhouse',
    // Furniture and yard things
    電腦桌: 'Computer Desk', 伺服器: 'Server', 書櫃: 'Bookshelf', 地球儀: 'Globe', 會議桌: 'Meeting Table', 櫃台鈴: 'Counter Bell', 沙發: 'Sofa',
    咖啡機: 'Coffee Machine', 盆栽: 'Potted Plant', 床: 'Bed', 紙箱: 'Cardboard Box', 壁架: 'Wall Shelf', 窗戶: 'Window', 發光冰櫃: 'Glowing Fridge',
    店門: 'Shop Door', 招牌: 'Sign', 垃圾桶: 'Trash Can', 路燈: 'Street Lamp', 冷氣室外機: 'AC Unit', 望遠鏡: 'Telescope', 樹: 'Tree', 灌木: 'Bush',
    荷葉: 'Lily Pad', 小船: 'Rowboat', 花台: 'Planter', 魔藥鍋: 'Cauldron', 藥水架: 'Potion Rack', 木箱: 'Crate', 木桶: 'Barrel', 椅子: 'Chair',
    吧台椅: 'Bar Stool', 書堆: 'Book Pile', 立牌: 'Standing Sign', 水塔: 'Water Tower', 天線: 'Antenna', 壁燈: 'Wall Lamp', 椰子樹: 'Palm Tree',
    海灘陽傘: 'Beach Umbrella', 躺椅: 'Deck Chair', 衝浪板: 'Surfboard', 火把: 'Torch', 營火: 'Campfire', 柴堆: 'Woodpile', 蘑菇: 'Mushroom',
    提燈: 'Lantern', 瀑布: 'Waterfall', 吊盆: 'Hanging Pot', 電錶箱: 'Meter Box', 爬藤: 'Vines', 窗台花箱: 'Window Box', 掛旗: 'Bunting',
    畫架: 'Easel', 小地毯: 'Rug', 立燈: 'Floor Lamp', 時鐘: 'Clock', 海報: 'Poster', 白板: 'Whiteboard', 販賣機: 'Vending Machine', 貓窩: 'Cat Bed',
    街機: 'Arcade Cabinet', 鋼琴: 'Piano', 電視遊樂器: 'Game Console', 水族箱: 'Aquarium', 獎盃櫃: 'Trophy Case', 壁爐: 'Fireplace',
    單人沙發: 'Armchair', 床頭櫃: 'Nightstand', 飲水機: 'Water Cooler', 懶骨頭: 'Beanbag', 電風扇: 'Fan', 蠟燭: 'Candle', 熊熊玩偶: 'Teddy Bear',
    流理台: 'Kitchen Counter', 居民會來泡茶: 'Residents come here to make tea', 熔岩燈: 'Lava Lamp', 月曆: 'Calendar', 軟木公告板: 'Cork Board',
    風景畫: 'Landscape Painting', 照片牆: 'Photo Wall', 飛鏢靶: 'Dartboard', 串燈: 'String Lights', 晚上會一閃一閃: 'They twinkle at night',
    公園長椅: 'Park Bench', 信箱: 'Mailbox', 白色柵欄: 'White Fence', 花園小矮人: 'Garden Gnome', 鳥屋: 'Birdhouse', 偶爾會有小鳥來: 'A bird visits now and then',
    水井: 'Well', 鞦韆: 'Swing', 雪人: 'Snowman', 噴水池: 'Fountain', 樹籬: 'Hedge', 花圃: 'Flower Bed', 向日葵: 'Sunflower', 仙人掌: 'Cactus',
    南瓜: 'Pumpkin', 天黑會變成南瓜燈: "Turns into a jack-o'-lantern after dark", 衣櫃: 'Wardrobe', 五斗櫃: 'Dresser',
    吉他: 'Guitar', 居民會來彈兩下: 'Residents come and strum it', 黑膠唱機: 'Record Player', 聽音樂的好地方: 'A good spot for music',
    打字機書桌: 'Typewriter Desk', 'AI 寫文件、居民寫日記都來這裡': 'Where AI mates write docs and residents write diaries',
    暖桌: 'Kotatsu', '大家圍著聊天，還有橘子': 'Everyone gathers round to chat. There are tangerines',
    霓虹燈: 'Neon Sign', 松樹: 'Pine', 岩石: 'Rock', 白樺: 'Birch', 竹子: 'Bamboo', 熱帶灌木: 'Tropical Bush', 楓樹: 'Maple', 櫻花樹: 'Cherry Tree',
    // Christmas
    聖誕節: 'Christmas',
    聖誕樹: 'Christmas Tree', '晚上燈會亮，頂上有星星': 'Lit up after dark, with a star on top', 禮物堆: 'Presents', 聖誕襪: 'Stockings', 掛在壁爐上面剛好: 'Just right over the fireplace',
    聖誕花圈: 'Wreath', 拐杖糖: 'Candy Canes', 薑餅屋: 'Gingerbread House', 天黑窗戶會亮燈: 'The windows light up after dark',
    // New Year
    '新年': 'New Year', '煙火': 'Fireworks', '房子後面的夜空放起煙火': 'Fireworks go up in the sky behind the house', '氣球束': 'Balloons', '香檳塔': 'Champagne Tower', '仙女棒': 'Sparklers', '天黑後閃得更亮': 'Brighter after dark', '倒數大鐘': 'Countdown Clock', '差一分鐘就十二點': 'One minute to midnight', '迷幻球': 'Disco Ball', '天黑後滿地都是光點': 'Throws spots of light about after dark', '彩紙拉炮': 'Party Popper', '派對布條': 'Party Bunting', 'DJ 台': 'DJ Booth', '派對點心': 'Party Snacks', '拍照框': 'Photo Frame', '星星氣球': 'Star Balloons', '紅地毯': 'Red Carpet', '紅龍柱': 'Velvet Rope', '派對蛋糕': 'Party Cake', '螢光棒': 'Glow Sticks', '天黑會發光': 'They glow after dark', '新年皇冠': 'New Year Tiara', '星星眼鏡': 'Star Glasses', '紳士高帽': 'Top Hat',
    // Christmas
    '雪橇': 'Sleigh', '後面載了一袋禮物': 'A sack of presents in the back', '胡桃鉗士兵': 'Nutcracker', '雪花水晶球': 'Snow Globe', '裡面一直在下雪': 'It never stops snowing inside', '聖誕燈串': 'Christmas Lights', '天黑後一閃一閃': 'Twinkling after dark', '聖誕紅': 'Poinsettia', '牛奶餅乾': 'Milk and Cookies', '留給聖誕老人的': 'Left out for Santa', '槲寄生': 'Mistletoe', '發光麋鹿': 'Light-up Reindeer', '天黑後整隻亮起來': 'All lit up after dark', '聖誕鈴鐺': 'Jingle Bells', '降臨曆': 'Advent Calendar', '小精靈帽': 'Elf Hat', '耳罩': 'Earmuffs',
    // Lunar New Year
    '春節': 'Lunar New Year', '紅燈籠': 'Red Lanterns', '天黑後亮起來': 'They light up after dark', '春聯': 'Spring Couplets', '福字': 'Fortune Sign', '鞭炮串': 'Firecrackers', '金桔盆栽': 'Kumquat Tree', '掛了兩個紅包': 'Two red envelopes hung on it', '梅花盆景': 'Plum Blossom', '水仙花': 'Narcissus', '糖果盒': 'Candy Tray', '紅包': 'Red Envelopes', '舞獅': 'Lion Dance', '會眨眼': 'It blinks', '宮燈': 'Palace Lantern', '金元寶': 'Gold Ingots', '麻將桌': 'Mahjong Table', '圍爐火鍋': 'Hot Pot', '一直冒著熱氣': 'Always steaming', '銅鑼': 'Gong', '茶具': 'Tea Set', '橘子盤': 'Mandarin Oranges', '舞獅頭': 'Lion Head', '財神帽': 'God of Wealth Hat', '包包頭': 'Hair Buns',
    // Valentine's Day
    '情人節': "Valentine's Day", '愛心氣球': 'Heart Balloons', '玫瑰花瓶': 'Vase of Roses', '愛心巧克力': 'Box of Chocolates', '玫瑰拱門': 'Rose Arch', '愛心雙人椅': 'Loveseat', '燭光晚餐': 'Candlelit Dinner', '燭火會閃，天黑更亮': 'The candles flicker, brighter after dark', '泰迪熊': 'Teddy Bear', '愛心吊飾': 'Heart Garland', '邱比特雕像': 'Cupid Statue', '愛心霓虹': 'Neon Heart', '天黑後亮粉紅色': 'Glows pink after dark', '玫瑰花瓣': 'Rose Petals', '馬卡龍塔': 'Macaron Stand', '愛情鎖': 'Love Locks', '音樂盒': 'Music Box', '小人偶會轉圈': 'The little dancer turns', '鬱金香': 'Tulips', '愛情鳥': 'Lovebirds', '偶爾會靠在一起': 'Now and then they lean together', '愛心頭飾': 'Floating Hearts', '天使翅膀': 'Cupid Wings', '愛心眼鏡': 'Heart Glasses', '花冠': 'Flower Crown',
    // Easter
    '復活節': 'Easter', '彩蛋籃': 'Egg Basket', '小雞': 'Chicks', '會低頭啄地': 'They peck at the ground', '野餐墊': 'Picnic Blanket', '巨大彩蛋': 'Giant Egg', '兔子石像': 'Rabbit Statue', '彩蛋樹': 'Egg Tree', '風信子': 'Hyacinths', '紅蘿蔔田': 'Carrot Patch', '彩蛋推車': 'Egg Cart', '鳥巢': "Bird's Nest", '彩蛋顏料': 'Egg Dye Kit', '兔子洞': 'Rabbit Burrow', '兔子偶爾探出頭': 'A rabbit pops out now and then', '春日花圈': 'Spring Wreath', '三角旗': 'Bunting', '小羊': 'Lamb', '紅蘿蔔蛋糕': 'Carrot Cake', '鳥浴盆': 'Bird Bath', '小鳥會來玩水': 'A little bird comes to splash', '兔耳': 'Bunny Ears', '蛋殼帽': 'Eggshell Cap', '春日草帽': 'Spring Bonnet',
    // Dragon Boat Festival
    '端午節': 'Dragon Boat Festival', '龍舟': 'Dragon Boat', '要放在水上': 'It goes on the water', '粽子': 'Rice Dumplings', '香包': 'Sachets', '艾草': 'Mugwort', '龍舟鼓': 'Festival Drum', '雄黃酒': 'Realgar Wine', '立蛋': 'Standing Egg', '正午才立得起來': 'It only stands at noon', '煮粽鍋': 'Dumpling Pot', '龍頭柱': 'Dragon Post', '船槳架': 'Paddle Rack', '隊旗': 'Race Flag', '菖蒲': 'Calamus', '五彩線': 'Five-colour Threads', '涼亭': 'Pavilion', '荷花': 'Lotus', '團扇': 'Silk Fan', '錦鯉': 'Koi', '在水裡繞圈游': 'They swim slow circles', '龍角': 'Dragon Horns', '划槳頭巾': "Racer's Headband", '斗笠': 'Straw Hat',
    // Summer Festival
    '夏日祭': 'Summer Festival', '撈金魚': 'Goldfish Scooping', '金魚會游來游去': 'The goldfish dart about', '風鈴': 'Wind Chime', '隨風輕輕擺動': 'It sways in the breeze', '西瓜': 'Watermelon', '游泳圈': 'Swim Ring', '祭典攤位': 'Festival Stall', '天黑後燈籠會亮': 'The lanterns light up after dark', '祭典燈籠': 'Paper Lanterns', '刨冰': 'Shaved Ice', '水球': 'Water Balloon Yo-yos', '太鼓': 'Taiko Drum', '套圈圈': 'Ring Toss', '棉花糖': 'Cotton Candy', '金魚團扇': 'Paper Fan', '蚊香豬': 'Mosquito Coil Pig', '一直冒著細細的煙': 'A thin thread of smoke rises', '充氣泳池': 'Paddling Pool', '牽牛花': 'Morning Glory', '彈珠汽水': 'Marble Soda', '狐狸面具': 'Fox Mask', '遮陽草帽': 'Sun Hat', '潛水鏡': 'Snorkel',
    // Mid-Autumn Festival
    '中秋節': 'Mid-Autumn Festival', '滿月': 'Full Moon', '房子後面升起一輪大月亮': 'A big full moon rises behind the house', '月餅': 'Mooncakes', '柚子': 'Pomelos', '兔子燈': 'Rabbit Lantern', '中秋烤肉': 'Barbecue', '炭火一直冒煙': 'The coals keep smoking', '玉兔搗藥': 'Jade Rabbit', '一直在搗藥': 'Always pounding away', '桂花樹': 'Osmanthus', '月洞門': 'Moon Gate', '賞月桌': 'Moon-viewing Table', '燈籠竿': 'Lantern Pole', '楊桃燈': 'Star Lantern', '水燈': 'River Lanterns', '放在水上，天黑會亮': 'They float, lit after dark', '雲月屏風': 'Moon Screen', '烤肉串': 'Skewers', '燈謎': 'Lantern Riddles', '月餅禮盒': 'Mooncake Box', '天燈': 'Sky Lantern', '飄上飄下，天黑會亮': 'It drifts up and down, lit after dark', '月亮燈': 'Moon Lamp', '柚子帽': 'Pomelo Hat', '月亮髮簪': 'Moon Hairpin',
    // Lv11 咖啡廳 (the café)
    '咖啡廳': 'Café', '咖啡吧台': 'Espresso Bar', '磨豆機小櫃': 'Grinder Cabinet', '黑板菜單': 'Chalkboard Menu', '甜點櫃': 'Pastry Case', '咖啡座': 'Café Table', '咖啡豆麻袋': 'Coffee Bean Sacks', '馬克杯架': 'Mug Shelf', '立式黑板': 'A-Frame Sign', '手沖咖啡台': 'Pour-Over Stand', '黑白格地磚': 'Checkered Tiles', '有人煮咖啡時會冒蒸氣': 'Steams while someone makes coffee', '晚上櫃子裡會亮燈': 'Lit inside after dark',
    // Lv12 溫室花園 (the greenhouse)
    '溫室花園': 'Greenhouse', '盆栽牆': 'Plant Wall', '澆水壺': 'Watering Can', '園藝工作台': 'Potting Bench', '龜背芋': 'Monstera', '蝴蝶蘭': 'Moth Orchid', '育苗盤': 'Seedling Tray', '玻璃生態瓶': 'Terrarium', '番茄架': 'Tomato Plant', '花車': 'Flower Cart', '蕨類花架': 'Fern Stand', '多肉組合': 'Succulent Tray', '檸檬樹盆栽': 'Potted Lemon Tree', '天堂鳥': 'Bird of Paradise', '香草箱': 'Herb Box', '爬藤格柵牆': 'Ivy Trellis',
    // Lv13 和風 (Japanese room)
    '和風': 'Japanese Room', '矮桌與坐墊': 'Low Table & Cushions', '松樹盆景': 'Pine Bonsai', '行燈': 'Paper Floor Lamp', '山水掛軸': 'Hanging Scroll', '石燈籠': 'Stone Lantern', '竹筒洗手缽': 'Bamboo Water Basin', '暖簾': 'Noren Curtain', '達摩不倒翁': 'Daruma Dolls', '和室被褥': 'Futon', '榻榻米': 'Tatami', '紙拉門牆': 'Shoji Wall', '晚上紙罩會亮': 'The paper glows after dark', '晚上窗裡點著燈': 'A light in its window after dark', '竹筒一直滴水': 'The bamboo spout keeps dripping', '一隻眼睛還沒畫': 'One eye still to paint',
    // Lv14 復古電玩 (retro games)
    '復古電玩': 'Retro Games', '映像管電視遊戲機': 'CRT TV & Console', '彈珠台': 'Pinball Machine', '卡帶收藏櫃': 'Cartridge Shelf', '夾娃娃機': 'Claw Machine', '掌機展示櫃': 'Handheld Display Case', '搖桿造型燈': 'Joystick Lamp', '像素勇者海報': 'Pixel Hero Poster', '桌上曲棍球': 'Air Hockey Table', '復古電腦': 'Retro Computer', '遊樂場地毯': 'Arcade Carpet', '有人玩時畫面上的小人會跑跳': 'The little hero runs and jumps while someone plays', '燈一圈一圈地跑': 'Its lights keep chasing round', '夾子在娃娃上面晃來晃去': 'The claw swings over the plush', '晚上紅球會亮': 'The red ball glows after dark', '冰球一直來回滑': 'The puck keeps sliding end to end', '綠色的字一行行冒出來': 'Green text keeps scrolling up',
    // Lv15 樂團 (the band)
    '樂團': 'The Band', '爵士鼓': 'Drum Kit', '電吉他與音箱': 'Electric Guitar & Amp', '合成器鍵盤': 'Synth Keyboard', '黑膠唱片牆': 'Record Wall', '復古麥克風': 'Vintage Mic', '音箱塔': 'Speaker Stack', '舞台燈架': 'Stage Lights', '演唱會海報': 'Gig Poster', '木箱鼓': 'Cajon', '木條吸音牆': 'Slat Wall', '有人打鼓時銅鈸會震': 'The cymbals shake while someone plays', '有人彈的時候燈會跑': 'Its lights run while someone plays', '低音喇叭跟著節奏震': 'The woofers thump to the beat', '晚上打出紅藍黃三色光': 'Red, blue and amber light after dark',
    // Lv16 海邊度假 (beach holiday)
    '海邊度假': 'Beach Holiday', '條紋吊床': 'Striped Hammock', '沙堡': 'Sandcastle', '救生圈': 'Lifebuoy', '冰桶': 'Cooler', '果汁攤車': 'Juice Cart', '沙灘玩具': 'Beach Toys', '漂流木邊桌': 'Driftwood Side Table', '沖腳水龍頭': 'Foot Shower', '海景窗': 'Sea View Window', '白木棧板': 'Whitewashed Boards', '微微地晃': 'Sways a little', '一直在滴水': 'Keeps dripping', '浪會打上來，晚上看得到月亮': 'Waves roll in; the moon comes out at night',
    // Lv17 森林小屋 (forest cabin)
    '森林小屋': 'Forest Cabin', '鑄鐵柴爐': 'Wood Stove', '搖椅': 'Rocking Chair', '掛牆獨木舟': 'Wall Canoe', '果醬櫃': 'Preserves Shelf', '樹墩桌': 'Stump Table', '蘑菇燈': 'Toadstool Lamp', '拼布木床': 'Patchwork Log Bed', '釣具桶': 'Fishing Gear', '劈柴墩': 'Chopping Block', '松木板牆': 'Knotty Pine Wall', '爐火一直在跳': 'The fire keeps flickering', '晚上會亮': 'Glows after dark',
    // Lv18 科幻太空 (space station)
    '科幻太空': 'Space Station', '導航控制台': 'Nav Console', '冬眠艙': 'Cryo Pod', '火箭模型': 'Model Rocket', '太空衣架': 'Spacesuit Stand', '舷窗': 'Porthole', '小機器人': 'Robot Pal', '電漿球燈': 'Plasma Lamp', '水耕菜架': 'Hydroponic Rack', '隕石展示櫃': 'Meteorite Case', '太空甲板': 'Station Deck', '太空艙壁': 'Station Hull Wall', '星圖上的小船一直在繞': 'A little ship keeps circling the star chart', '裡面有人在睡': 'Someone is asleep in there', '星星會閃': 'The stars twinkle', '偶爾會眨眼': 'Blinks now and then',
    // Lv19 賽博龐克 (cyberpunk)
    '賽博龐克': 'Cyberpunk', '駭客工作台': 'Hacker Rig', '霓虹機車': 'Neon Bike', '全息錦鯉': 'Holo Koi', '雨夜城市窗': 'Rainy City Window', '街頭塗鴉': 'Graffiti', '配電箱': 'Fuse Box', '小無人機': 'Drone', '光纖盆栽': 'Fibre-Optic Plant', '冒煙排氣口': 'Steam Vent', '濕柏油路': 'Wet Asphalt', '程式碼一直在跑': 'The code never stops scrolling', '車底會發光': 'Glows underneath', '光做的錦鯉在游': 'A koi made of light swims round', '窗外一直在下雨': 'It never stops raining out there',
    // Lv20 王者殿堂 (hall of kings, a prize stop)
    '王者殿堂': 'Hall of Kings', '黃金王座': 'Golden Throne', '國王': 'King', '坐上去就是國王': 'Sit down and you\'re royalty', '王冠、王袍、紅披風': 'Crown, royal robe and a red cape',
    // Lv21 傳說巨龍 (the dragon, a prize stop)
    '傳說巨龍': 'Legendary Dragon', '沉睡小龍': 'Sleeping Dragon', '龍騎士': 'Dragon Knight', '睡得很熟，偶爾冒一口煙': 'Fast asleep, now and then a puff of smoke', '龍角頭盔、銀色鎧甲、綠披風': 'Horned helm, silver armor and a green cape',
    // Lv22 星空天文台 (the observatory, a prize stop)
    '星空天文台': 'Stargazer Observatory', '天文台': 'Observatory', '天文學家': 'Astronomer', '天黑以後望遠鏡會亮': 'The telescope lights up after dark', '星星尖帽配星空長袍': 'A starry pointed hat and a night-sky robe',
    // Lv9 收藏 (a collector's things), filled out
    '瓶中船': 'Ship in a Bottle', '恐龍化石': 'Dinosaur Fossil', '礦石標本櫃': 'Mineral Cabinet', '公仔展示櫃': 'Figure Shelf', '郵票收藏框': 'Stamp Collection', '小扭蛋機': 'Capsule Toy Machine', '復古相機櫃': 'Vintage Cameras', '拼花木地板': 'Parquet Floor', '一整副骨架': 'A whole skeleton', '水晶會微微發光': 'The crystals glow softly', '偶爾會掉出一顆': 'Now and then one drops out',
    // Lv10 傳說角色 (the legend's statue)
    '冷酷吉米雕像': 'Cool Jimmy Statue', '大理石刻的，披風是紅石頭': 'Carved in marble, the cape in red stone',
    // Skies: meteors, lanterns, the Milky Way, a UFO
    '流星雨': 'Meteor Shower', '房子後面一顆顆流星劃過': 'Shooting stars streak by behind the house', '天燈夜': 'Lantern Night', '暖暖的天燈慢慢飄上天': 'Warm paper lanterns drift slowly up', '銀河': 'Milky Way', '一整條星星橫過夜空': 'A whole river of stars across the night', '幽浮': 'UFO', '飛碟在房子後面晃來晃去，偶爾放光': 'A saucer bobs about behind the house, now and then shining a beam',
    // Halloween
    '萬聖節': 'Halloween', '蝙蝠': 'Bats', '紫色的夜空飛滿蝙蝠': 'Bats fill a purple night sky', '墓碑': 'Gravestone', '蜘蛛網': 'Cobweb', '小蜘蛛會垂下來': 'A little spider drops down', '小幽靈': 'Little Ghost', '在空中飄': 'It floats about', '糖果鍋': 'Candy Cauldron', '南瓜燈': "Jack-o'-lanterns", '天黑後臉會亮': 'Their faces glow after dark', '骷髏': 'Skeleton', '棺材': 'Coffin', '稻草人': 'Scarecrow', '鬼樹': 'Haunted Tree', '掛著一盞小燈籠': 'A little lantern hangs from it', '骷髏蠟燭': 'Skull Candles', '燭火會閃': 'The flames flicker', '魔女掃帚': "Witch's Broom", '黑貓': 'Black Cat', '水晶球': 'Crystal Ball', '裡面霧氣在轉': 'Mist swirls inside', '蝙蝠吊飾': 'Bat Garland', '巫婆帽': 'Witch Hat', '南瓜帽': 'Pumpkin Hat', '惡魔角': 'Devil Horns',
    // Christmas
    '聖誕老人': 'Santa', '紅外套、白頭髮，禮物送到了': 'Red coat, white hair, presents delivered',
    // Lunar New Year
    '唐裝': 'Tang Suit', '紅底金邊，新年快樂': 'Red and gold, happy new year',
    // Easter
    '兔兔': 'Bunny', '耳朵很長，會偷吃紅蘿蔔': 'Long ears, steals carrots',
    // Summer Festival
    '浴衣': 'Yukata', '穿去逛夏日祭': 'Dressed for the summer festival',
    // Halloween
    '吸血鬼': 'Vampire', '臉色蒼白，披風裡是紅色的': 'Pale face, a cape lined with red',
    '搖滾巨星': 'Rock Star', '紅色刺蝟頭配黑皮衣': 'Red spiky hair and a black leather jacket',
    刺蝟頭: 'Spiky Hair', 王冠: 'Crown', 皮衣: 'Leather Jacket', 王袍: 'Royal Robe', 龍角頭盔: 'Dragon Helm', 星星帽: 'Star Hat', 鎧甲: 'Armor', 星空袍: 'Star Robe',
    // Silly extras
    '身上的怪東西': 'Silly extras', '狐狸尾巴': 'Fox Tail', '恐龍尾巴': 'Dino Tail', '惡魔尾巴': 'Devil Tail', '蝙蝠翅膀': 'Bat Wings', '噴射背包': 'Jetpack', '隨時準備起飛': 'Ready for take-off', '丁字褲': 'Thong', '穿在褲子外面，很有自信': 'Worn over the trousers, with confidence', '芭蕾舞裙': 'Tutu', '草裙': 'Grass Skirt', '小鴨泳圈': 'Duck Float', '上班也要套著': 'Worn at work too', '內褲外穿': 'Super Briefs', '領結': 'Bow Tie', '大金鍊': 'Gold Chain', '條紋圍巾': 'Striped Scarf', '花環': 'Lei', '八字鬍': 'Moustache', '小丑鼻': 'Clown Nose',
    // Skies
    螢火蟲: 'Fireflies', 天黑了在草地上飛: 'They drift over the grass after dark', 極光: 'Aurora', 房子後面的天空亮起綠光: 'Green light fills the sky behind the house',
    // Building blocks, and pieces that only come with a blueprint
    磚地基: 'Brick Foundation', 草地方塊: 'Grass Block', 室內: 'Indoor', 樓梯: 'Stairs', 木平台: 'Wooden Deck', 閣樓: 'Loft', 水池: 'Pond',
    玻璃屋: 'Glass House', 旋轉樓梯: 'Spiral Stairs',
    工作站: 'Workstation', 全息投影: 'Hologram', 螢幕牆: 'Screen Wall', 管線: 'Pipes',
    // Achievements
    第一個任務: 'First Task', 'AI 夥伴做完第一件事': 'Your AI mate finishes its first job',
    做完一百件: 'A Hundred Done', 'AI 一共做完 100 件事': 'AI mates finish 100 jobs in total',
    工具狂人: 'Tool Maniac', 'AI 一共動手 1000 次': 'AI mates use tools 1,000 times',
    改檔職人: 'File Smith', '一共改了 500 次檔案': '500 file edits in total',
    博覽群書: 'Well Read', '一共看了 500 次檔案': '500 file reads in total',
    人多好辦事: 'Many Hands', '同時有 5 位小幫手': '5 helpers at the same time',
    夜貓子: 'Night Owl', '凌晨 0–5 點還在上工': 'Still at work between midnight and 5 am',
    早起的鳥兒: 'Early Bird', '早上 5–7 點就開工': 'At work between 5 and 7 am',
    除蟲專家: 'Exterminator', '抓到 10 隻 bug': 'Catch 10 bugs',
    專注新手: 'Focus Beginner', 完成第一個番茄鐘: 'Finish your first pomodoro',
    心流大師: 'Flow Master', '完成 25 個番茄鐘': 'Finish 25 pomodoros',
    全勤獎: 'Perfect Attendance', '連續 7 天上工': 'Work 7 days in a row',
    收藏家: 'Collector', '收集 10 件物品': 'Collect 10 items',
    圖鑑完成: 'Collection Complete', 收集所有物品: 'Collect every item',
    第一抽: 'First Pull', 第一次招募: 'Recruit for the first time',
    拆箱達人: 'Unboxer', '打開 10 個包裹': 'Open 10 packages',
    第三類接觸: 'Close Encounter', '目睹 UFO 飛過': 'See a UFO fly by',
    百小時夥伴: 'Hundred-Hour Mates', '一起待了 100 小時': 'Spend 100 hours together',
    進入心流: 'In the Flow', '同一件事專注 25 分鐘': 'Stay on one thing for 25 minutes',
    專注職人: 'Focus Pro', '專心滿 25 分鐘，累積 50 次': 'Stay focused for 25 minutes, 50 times',
    天天報到: 'Daily Regular', '連續簽到 7 天': 'Check in 7 days in a row',
    // Blueprints and their floors
    街角小店: 'Corner Shop', '墊高一層的磚造小店，樓下是街道，上面有露台、閣樓和屋頂花園': 'A brick shop one level above the street, with a terrace, a loft and a roof garden',
    賽博公寓: 'Cyber Apartment', '霓虹街道上方的公寓，附發光陽台、頂樓、加蓋小房和後巷': 'An apartment over a neon street, with a glowing balcony, a rooftop, an add-on room and a back alley',
    湖畔溫室: 'Lakeside Greenhouse', '湖面上的高腳木平台，兩間玻璃溫室種滿植物，還有釣魚碼頭和屋頂露台': 'A stilted deck over a lake: two glass greenhouses full of plants, a fishing pier and a roof terrace',
    熱帶海邊小屋: 'Tropical Beach Hut', '白沙灘上的竹子高腳屋，椰子樹、陽傘和躺椅，木棧橋一路伸進藍綠色的淺海': 'A bamboo stilt house on white sand with palms, umbrellas and deck chairs, and a boardwalk out into the turquoise shallows',
    森林溫馨木屋: 'Cozy Forest Cabin', '森林裡的圓木小屋，屋前有營火和門廊，後面的小山丘有瀑布流進池塘': 'A log cabin in the woods with a campfire and a porch; behind it a waterfall runs down a small hill into a pond',
    街道: 'Street', 樓梯平台: 'Landing', 店內: 'Shop', 露台: 'Terrace', 屋頂花園: 'Roof Garden', 公寓: 'Apartment', 陽台: 'Balcony', 頂樓: 'Rooftop',
    加蓋小房: 'Add-on Room', 後巷: 'Back Alley', 湖: 'Lake', 下層平台: 'Lower Deck', 溫室: 'Greenhouse', 側翼溫室: 'Side Greenhouse',
    釣魚碼頭: 'Fishing Pier', 屋頂露台: 'Roof Terrace', 海: 'Sea', 竹屋: 'Bamboo Hut', 棧橋: 'Boardwalk', 木屋: 'Cabin', 門廊: 'Porch', 山丘: 'Hill', 池塘: 'Pond',
    // Parts for a home-made character
    人臉: 'Face', 忍者頭巾: 'Ninja Hood', 太空頭盔: 'Space Helmet', 白盔: 'White Helm', 光頭: 'Bald', 短髮: 'Short Hair', 亂髮: 'Messy Hair',
    廚師帽: 'Chef Hat', 襯衫: 'Shirt', 實驗袍: 'Lab Coat', 毛茸茸: 'Fluffy', 金屬: 'Metal', 機甲: 'Mech', 忍者服: 'Ninja Suit', 圍裙: 'Apron',
    太空衣: 'Space Suit', 素面: 'Plain', 無: 'None', 貓尾巴: 'Cat Tail', 披風: 'Cape', 背包: 'Backpack',
    // Weather, shelves
    自動: 'Auto', 晴天: 'Clear', 下雨: 'Rain', 下雪: 'Snow', 櫻花: 'Petals', 落葉: 'Leaves',
    家具: 'Furniture', 燈: 'Lights', 掛飾: 'Wall decor', 戶外: 'Outdoor',
    植物: 'Plants',
    欄杆: 'Railing',
    // What characters say on their own
    '📖 這本好看': "📖 This one's good", '📚 再一章就好': '📚 Just one more chapter', '☕ 好香～': '☕ Smells great', '☕ 續杯': '☕ Refill',
    '🛋️ 躺一下': '🛋️ Lying down a bit', '😌 好舒服': '😌 So comfy', '🎵 ♪～': '🎵 ♪～', '🎶 這首超讚': '🎶 Love this one',
    '🎮 再一場！': '🎮 One more round!', '🎮 破關了！': '🎮 Beat it!', '🎨 畫點東西': '🎨 Drawing something', '🖌️ 嗯…': '🖌️ Hmm…',
    '✏️ 寫日記': '✏️ Writing my diary', '📝 記一下': '📝 Noting that down', '💬 哈囉～': '💬 Hello!', '💬 今天好嗎？': "💬 How's your day?",
    '💻 偷用一下電腦': '💻 Borrowing the computer', '💻 查個東西': '💻 Looking something up', '🌐 滑一下': '🌐 Scrolling a bit', '🌐 有新消息': '🌐 Something new',
  };

  // A name or line from the data tables: its English, or the text itself when there is none (Words.name).
  const english = (zh) => (typeof zh === 'string' && Object.hasOwn(TABLE, zh) ? TABLE[zh] : zh);

  // Why the building rules (iso.js) refuse something. They answer in Chinese, compared with the Mac's to the
  // letter (mac/tools/check-all.sh), so the English is looked up here where the answer is shown; the Mac
  // has it next to each (IsoModel.swift). '#': a number, the same ones in the same order.
  const REFUSALS = {
    '外圍還有蓋好的東西，先拆掉才能換小塊的地': 'Something is still built near the edge. Remove it before switching to a smaller plot',
    '外圍還有家具或植物，先收起來才能換小塊的地': 'Furniture or plants are still near the edge. Put them away before switching to a smaller plot',
    沒有這一層: 'No such level',
    '地最大 #×#，這邊鋪不出去了': "The ground can be #×# at most: it can't go further this way",
    '上面有實心的地基，蓋不進去': 'A solid foundation above is in the way',
    這裡已經有樓梯了: 'There are stairs here already',
    會擋住另一座樓梯的上下口: 'That would block the end of another staircase',
    樓梯要連接兩個不同高度的地方: 'Stairs join two places at different heights',
    樓梯兩端都要是地板: 'Both ends of the stairs need floor',
    '樓梯要走直線：兩端要在同一排': 'Stairs run straight: both ends must be in one row',
    '太陡了：這個高度至少要隔 # 格': 'Too steep: this height needs at least # tiles between',
    這裡放不了: "It can't go here",
    太高了: 'Too high',
    至少要留一格地: 'At least one square of ground has to stay',
    指到地板的邊才能放欄杆: 'Point at the edge of a floor to put up a railing',
    水池邊放不了欄杆: "A railing can't go on the edge of a pool",
    指到地板的邊才能蓋牆: 'Point at the edge of a floor to build a wall',
    先選一種牆: 'Pick a wall first',
    '樓梯要放在地板上，旁邊要有比較高的地方': 'Stairs go on a floor with something higher next to it',
    高台前面要有比較低的地板: 'There must be lower floor in front of the raised level',
    '旁邊要有比較高的地方，樓梯才有地方爬': 'Stairs need something higher next to them to climb',
    樓梯底下要有地板可以落腳: 'The foot of the stairs needs floor to stand on',
    '太高了，樓梯前面要留更多地板': 'Too high: leave more floor in front of the stairs',
    '旋轉樓梯要放在地板頂面上，旁邊要有比較高的地方': 'Spiral stairs go on top of a floor with something higher next to it',
    '旁邊要有比較高的地方（最多五層）': 'There must be something higher next to it (five levels at most)',
    旋轉樓梯旁邊要有同高的地板可以走進去: 'Spiral stairs need floor at the same height beside them to step in from',
    這裡蓋不了旋轉樓梯: "Spiral stairs can't be built here",
  };
  // One of those in English, or the text itself when it isn't one.
  const refusal = (zh) => {
    const nums = String(zh).match(/\d+/g) || [];
    const key = String(zh).replace(/\d+/g, '#');
    return Object.hasOwn(REFUSALS, key) ? REFUSALS[key].replace(/#/g, () => nums.shift()) : zh;
  };

  // The words in the language asked for, for code that knows it by a function: zh() true for Chinese.
  // t(zh, en) a sentence written in place; name(zh) one from the tables (Words.t and Words.name on the Mac).
  const speaker = (zh) => ({
    t: (zhText, en) => (zh() ? zhText : en),
    name: (zhText) => (zh() ? zhText : english(zhText)),
  });

  return { TABLE, REFUSALS, english, refusal, speaker };
});
