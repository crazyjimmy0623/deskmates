import Foundation

// The words people read. The game's data (item names, hints, what characters say) is written in Chinese, the same
// text Deskmates' JavaScript produces, so deskart-check can compare the two. English is looked up here when it is shown.
public enum Words {
    /// Set by the app from its language setting. Off (the default) gives the original Chinese everywhere.
    public static var english = false

    /// A sentence written in place, in both languages.
    public static func t(_ zh: String, _ en: @autoclosure () -> String) -> String { english ? en() : zh }

    /// A name or line that comes from the data tables: its English, or the text itself when there is none.
    public static func name(_ zh: String) -> String { english ? (table[zh] ?? zh) : zh }
    /// Your name: only the stock one is translated, a name you typed stays as typed.
    public static func userName(_ saved: String?) -> String { saved == nil || saved == "你" ? name("你") : saved! }

    static let table: [String: String] = [
        // Stations
        "寫程式": "Coding", "下指令": "Running commands", "閱讀": "Reading", "上網": "Browsing", "寫作": "Writing", "畫畫": "Drawing",
        "玩遊戲": "Gaming", "聽音樂": "Listening to music", "聊天": "Chatting", "開會": "Meeting", "等待": "Waiting", "休息": "Resting", "喝咖啡": "Coffee",
        // Rarity
        "初始": "Starter", "普通": "Common", "稀有": "Rare", "史詩": "Epic", "傳說": "Legendary", "秘密": "Secret",
        // Characters
        "上班族": "Office Worker", "準時打卡，偶爾摸魚": "Clocks in on time, slacks off now and then",
        "研究員": "Researcher", "把 bug 變成 feature": "Turns bugs into features",
        "貓貓": "Kitty", "會踩鍵盤": "Walks on the keyboard",
        "機器人": "Robot", "嗶嗶，任務完成": "Beep beep, task complete",
        "暴走機器人": "Rogue Robot", "不要惹它": "Don't provoke it",
        "小騎士": "Little Knight", "數字地下城來的，白盔 T 面罩": "From Number Dungeon: white helm, T-shaped visor",
        "忍者": "Ninja", "悄悄地 commit": "Commits quietly",
        "廚師": "Chef", "義大利麵程式碼專家": "Spaghetti code specialist",
        "太空人": "Astronaut", "在雲端工作": "Works in the cloud",
        "冷酷吉米": "Cool Jimmy", "白盔白身、紅披風，話不多": "White helm, white armor, red cape. Doesn't say much",
        "米亞": "Mia", "《怪物食光》來的，護目鏡不離身": "From Monster Meal Time, never without her goggles",
        "邦邦": "Bunbun", "《怪物食光》來的，湯勺拿在手上": "From Monster Meal Time, ladle in hand",
        "你": "You", "AI 夥伴": "AI Mate", "我的角色": "My Character",
        // Accessories
        "派對帽": "Party Hat", "小花": "Flower", "眼鏡": "Glasses", "蝴蝶結": "Bow", "耳機": "Headphones", "墨鏡": "Sunglasses", "光環": "Halo", "VR 眼鏡": "VR Headset",
        // Floors
        "金屬網格": "Metal Grid", "霓虹地磚": "Neon Tiles", "木地板": "Wood Floor", "磁磚": "Tiles", "地毯": "Carpet", "石磚": "Stone Bricks", "大理石": "Marble",
        "紅陶磚": "Terracotta", "木棧板": "Decking", "沙灘": "Sand", "星星地毯": "Star Carpet", "草地": "Grass",
        // Walls
        "酒紅牆": "Wine Wall", "霓虹金屬牆": "Neon Metal Wall", "米色牆": "Beige Wall", "紅磚牆": "Red Brick Wall", "深藍牆": "Navy Wall", "薄荷牆": "Mint Wall",
        "木板牆": "Plank Wall", "竹牆": "Bamboo Wall", "圓木牆": "Log Wall", "石牆": "Stone Wall", "玻璃溫室": "Glass Greenhouse",
        // Furniture and yard things
        "電腦桌": "Computer Desk", "伺服器": "Server", "書櫃": "Bookshelf", "地球儀": "Globe", "會議桌": "Meeting Table", "櫃台鈴": "Counter Bell", "沙發": "Sofa",
        "咖啡機": "Coffee Machine", "盆栽": "Potted Plant", "床": "Bed", "紙箱": "Cardboard Box", "壁架": "Wall Shelf", "窗戶": "Window", "發光冰櫃": "Glowing Fridge",
        "店門": "Shop Door", "招牌": "Sign", "垃圾桶": "Trash Can", "路燈": "Street Lamp", "冷氣室外機": "AC Unit", "望遠鏡": "Telescope", "樹": "Tree", "灌木": "Bush",
        "荷葉": "Lily Pad", "小船": "Rowboat", "花台": "Planter", "魔藥鍋": "Cauldron", "藥水架": "Potion Rack", "木箱": "Crate", "木桶": "Barrel", "椅子": "Chair",
        "吧台椅": "Bar Stool", "書堆": "Book Pile", "立牌": "Standing Sign", "水塔": "Water Tower", "天線": "Antenna", "壁燈": "Wall Lamp", "椰子樹": "Palm Tree",
        "海灘陽傘": "Beach Umbrella", "躺椅": "Deck Chair", "衝浪板": "Surfboard", "火把": "Torch", "營火": "Campfire", "柴堆": "Woodpile", "蘑菇": "Mushroom",
        "提燈": "Lantern", "瀑布": "Waterfall", "吊盆": "Hanging Pot", "電錶箱": "Meter Box", "爬藤": "Vines", "窗台花箱": "Window Box", "掛旗": "Bunting",
        "畫架": "Easel", "小地毯": "Rug", "立燈": "Floor Lamp", "時鐘": "Clock", "海報": "Poster", "白板": "Whiteboard", "販賣機": "Vending Machine", "貓窩": "Cat Bed",
        "街機": "Arcade Cabinet", "鋼琴": "Piano", "電視遊樂器": "Game Console", "水族箱": "Aquarium", "獎盃櫃": "Trophy Case", "壁爐": "Fireplace",
        "單人沙發": "Armchair", "床頭櫃": "Nightstand", "飲水機": "Water Cooler", "懶骨頭": "Beanbag", "電風扇": "Fan", "蠟燭": "Candle", "熊熊玩偶": "Teddy Bear",
        "流理台": "Kitchen Counter", "居民會來泡茶": "Residents come here to make tea", "熔岩燈": "Lava Lamp", "月曆": "Calendar", "軟木公告板": "Cork Board",
        "風景畫": "Landscape Painting", "照片牆": "Photo Wall", "飛鏢靶": "Dartboard", "串燈": "String Lights", "晚上會一閃一閃": "They twinkle at night",
        "公園長椅": "Park Bench", "信箱": "Mailbox", "白色柵欄": "White Fence", "花園小矮人": "Garden Gnome", "鳥屋": "Birdhouse", "偶爾會有小鳥來": "A bird visits now and then",
        "水井": "Well", "鞦韆": "Swing", "雪人": "Snowman", "噴水池": "Fountain", "樹籬": "Hedge", "花圃": "Flower Bed", "向日葵": "Sunflower", "仙人掌": "Cactus",
        "南瓜": "Pumpkin", "天黑會變成南瓜燈": "Turns into a jack-o'-lantern after dark", "衣櫃": "Wardrobe", "五斗櫃": "Dresser",
        "吉他": "Guitar", "居民會來彈兩下": "Residents come and strum it", "黑膠唱機": "Record Player", "聽音樂的好地方": "A good spot for music",
        "打字機書桌": "Typewriter Desk", "AI 寫文件、居民寫日記都來這裡": "Where AI mates write docs and residents write diaries",
        "暖桌": "Kotatsu", "大家圍著聊天，還有橘子": "Everyone gathers round to chat. There are tangerines",
        "霓虹燈": "Neon Sign", "松樹": "Pine", "岩石": "Rock", "白樺": "Birch", "竹子": "Bamboo", "熱帶灌木": "Tropical Bush", "楓樹": "Maple", "櫻花樹": "Cherry Tree",
        // Building blocks, and pieces that only come with a blueprint
        "磚地基": "Brick Foundation", "草地方塊": "Grass Block", "室內": "Indoor", "樓梯": "Stairs", "木平台": "Wooden Deck", "閣樓": "Loft", "水池": "Pond",
        "玻璃屋": "Glass House", "旋轉樓梯": "Spiral Stairs",
        "工作站": "Workstation", "全息投影": "Hologram", "螢幕牆": "Screen Wall", "管線": "Pipes",
        // Achievements
        "第一個任務": "First Task", "AI 夥伴做完第一件事": "Your AI mate finishes its first job",
        "做完一百件": "A Hundred Done", "AI 一共做完 100 件事": "AI mates finish 100 jobs in total",
        "工具狂人": "Tool Maniac", "AI 一共動手 1000 次": "AI mates use tools 1,000 times",
        "改檔職人": "File Smith", "一共改了 500 次檔案": "500 file edits in total",
        "博覽群書": "Well Read", "一共看了 500 次檔案": "500 file reads in total",
        "人多好辦事": "Many Hands", "同時有 5 位小幫手": "5 helpers at the same time",
        "夜貓子": "Night Owl", "凌晨 0–5 點還在上工": "Still at work between midnight and 5 am",
        "早起的鳥兒": "Early Bird", "早上 5–7 點就開工": "At work between 5 and 7 am",
        "除蟲專家": "Exterminator", "抓到 10 隻 bug": "Catch 10 bugs",
        "專注新手": "Focus Beginner", "完成第一個番茄鐘": "Finish your first pomodoro",
        "心流大師": "Flow Master", "完成 25 個番茄鐘": "Finish 25 pomodoros",
        "全勤獎": "Perfect Attendance", "連續 7 天上工": "Work 7 days in a row",
        "收藏家": "Collector", "收集 10 件物品": "Collect 10 items",
        "圖鑑完成": "Collection Complete", "收集所有物品": "Collect every item",
        "第一抽": "First Pull", "第一次招募": "Recruit for the first time",
        "拆箱達人": "Unboxer", "打開 10 個包裹": "Open 10 packages",
        "第三類接觸": "Close Encounter", "目睹 UFO 飛過": "See a UFO fly by",
        "百小時夥伴": "Hundred-Hour Mates", "一起待了 100 小時": "Spend 100 hours together",
        "進入心流": "In the Flow", "同一件事專注 25 分鐘": "Stay on one thing for 25 minutes",
        "專注職人": "Focus Pro", "專心滿 25 分鐘，累積 50 次": "Stay focused for 25 minutes, 50 times",
        "天天報到": "Daily Regular", "連續簽到 7 天": "Check in 7 days in a row",
        // Blueprints and their floors
        "街角小店": "Corner Shop", "墊高一層的磚造小店，樓下是街道，上面有露台、閣樓和屋頂花園": "A brick shop one level above the street, with a terrace, a loft and a roof garden",
        "賽博公寓": "Cyber Apartment", "霓虹街道上方的公寓，附發光陽台、頂樓、加蓋小房和後巷": "An apartment over a neon street, with a glowing balcony, a rooftop, an add-on room and a back alley",
        "湖畔溫室": "Lakeside Greenhouse", "湖面上的高腳木平台，兩間玻璃溫室種滿植物，還有釣魚碼頭和屋頂露台": "A stilted deck over a lake: two glass greenhouses full of plants, a fishing pier and a roof terrace",
        "熱帶海邊小屋": "Tropical Beach Hut", "白沙灘上的竹子高腳屋，椰子樹、陽傘和躺椅，木棧橋一路伸進藍綠色的淺海": "A bamboo stilt house on white sand with palms, umbrellas and deck chairs, and a boardwalk out into the turquoise shallows",
        "森林溫馨木屋": "Cozy Forest Cabin", "森林裡的圓木小屋，屋前有營火和門廊，後面的小山丘有瀑布流進池塘": "A log cabin in the woods with a campfire and a porch; behind it a waterfall runs down a small hill into a pond",
        "街道": "Street", "樓梯平台": "Landing", "店內": "Shop", "露台": "Terrace", "屋頂花園": "Roof Garden", "公寓": "Apartment", "陽台": "Balcony", "頂樓": "Rooftop",
        "加蓋小房": "Add-on Room", "後巷": "Back Alley", "湖": "Lake", "下層平台": "Lower Deck", "溫室": "Greenhouse", "側翼溫室": "Side Greenhouse",
        "釣魚碼頭": "Fishing Pier", "屋頂露台": "Roof Terrace", "海": "Sea", "竹屋": "Bamboo Hut", "棧橋": "Boardwalk", "木屋": "Cabin", "門廊": "Porch", "山丘": "Hill", "池塘": "Pond",
        // Parts for a home-made character
        "人臉": "Face", "忍者頭巾": "Ninja Hood", "太空頭盔": "Space Helmet", "白盔": "White Helm", "光頭": "Bald", "短髮": "Short Hair", "亂髮": "Messy Hair",
        "廚師帽": "Chef Hat", "襯衫": "Shirt", "實驗袍": "Lab Coat", "毛茸茸": "Fluffy", "金屬": "Metal", "機甲": "Mech", "忍者服": "Ninja Suit", "圍裙": "Apron",
        "太空衣": "Space Suit", "素面": "Plain", "無": "None", "貓尾巴": "Cat Tail", "披風": "Cape", "背包": "Backpack",
        // Weather, shelves
        "自動": "Auto", "晴天": "Clear", "下雨": "Rain", "下雪": "Snow", "櫻花": "Petals", "落葉": "Leaves",
        "家具": "Furniture", "燈": "Lights", "掛飾": "Wall decor", "戶外": "Outdoor",
        "燈都在這裡。點一下放下去（壁燈、串燈、霓虹燈掛到牆上），按 R 轉方向，點放好的可以搬": "All the lights. Click to place one (wall lamps, string lights and neon go on a wall), press R to turn it, click a placed one to move it", "植物": "Plants",
        // Building hints
        "點家具放進房間，按 R 或右下的按鈕轉方向。點房間裡的家具可以搬，右鍵刪掉": "Click furniture to place it. Press R or the button at the bottom right to turn it. Click a placed piece to move it, right-click to delete",
        "點一下掛到牆上，按 R 換另一面牆。點牆上的東西可以搬，右鍵拿掉": "Click to hang it on a wall, press R for the other wall. Click a hung piece to move it, right-click to take it down",
        "院子、街上、海邊、水上用的。點一下放下去，按 R 轉方向，點放好的可以搬": "For yards, streets, beaches and the water. Click to place, press R to turn, click a placed piece to move it",
        "半透明的就是會放下去的位置。點頂面往上疊，點側面往旁邊接，點空地往外鋪地（最大 16×16，超過 64 格每格 8 🪙）": "The see-through block shows where it will go. Click a top to stack, a side to extend, bare ground to lay more land (16×16 at most; past 64 squares each one is 8 🪙)",
        "發綠光的格子可以放樓梯，點下去會往旁邊比較高的地方爬上去。沒有綠格子？先在地板上疊一塊方塊當高台，樓梯放在它旁邊": "Green tiles can take stairs; click one and they climb to the higher ground beside it. No green tiles? Stack a block on the floor as a ledge and put the stairs next to it",
        "發綠光的格子可以放旋轉樓梯，一格就能繞上去，最多五層。旁邊要有同高的地板可以走進去": "Green tiles can take spiral stairs; they climb within one tile, up to five levels. They need a floor at the same height beside them to step off onto",
        "指到的東西會變紅，點一下就拆掉。疊高的方塊一次拆一層；鋪的地先變回草地，再拆草地就挖空": "What you point at turns red; click to remove it. Stacked blocks come off one level at a time; paved ground turns back to grass, and removing grass leaves a hole",
        "選一種地板，點一格換一格；按住 Shift 點，整層一起換": "Pick a floor; click a tile to change it, or Shift-click to change the whole storey",
        "選一種牆，點地板的邊立一面牆；點同樣的牆拆掉，點別種牆換樣式。欄杆也在這裡，點邊放、再點一次拆": "Pick a wall, then click the edge of a floor to put one up; click the same wall to take it down, another kind to repaint it. The railing is here too: click an edge to put it up, again to take it down",
        "欄杆": "Railing",
        "換地、蓋藍圖，或調時間和天氣": "Change the plot, build a blueprint, or set the time and weather",
        "點植物種在草地上，沿外圍種一圈就是背景。點已經種好的可以搬": "Click plants to plant them on the grass; a ring around the edge makes a backdrop. Click a planted one to move it",
        // What characters say on their own
        "📖 這本好看": "📖 This one's good", "📚 再一章就好": "📚 Just one more chapter", "☕ 好香～": "☕ Smells great", "☕ 續杯": "☕ Refill",
        "🛋️ 躺一下": "🛋️ Lying down a bit", "😌 好舒服": "😌 So comfy", "🎵 ♪～": "🎵 ♪～", "🎶 這首超讚": "🎶 Love this one",
        "🎮 再一場！": "🎮 One more round!", "🎮 破關了！": "🎮 Beat it!", "🎨 畫點東西": "🎨 Drawing something", "🖌️ 嗯…": "🖌️ Hmm…",
        "✏️ 寫日記": "✏️ Writing my diary", "📝 記一下": "📝 Noting that down", "💬 哈囉～": "💬 Hello!", "💬 今天好嗎？": "💬 How's your day?",
        "💻 偷用一下電腦": "💻 Borrowing the computer", "💻 查個東西": "💻 Looking something up", "🌐 滑一下": "🌐 Scrolling a bit", "🌐 有新消息": "🌐 Something new",
    ]
}
